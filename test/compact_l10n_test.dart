import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/l10n/app_localizations_en.dart';
import 'package:mornye/l10n/supported_locales.dart';

import '../scripts/gen_l10n.dart';

void main() {
  test('a translation loses stray spaces, and an empty one is English', () {
    expect(
      cleanTranslation(
        {'title': 'Layout', 'joiner': ' and ', 'label': 'Exclusive access'},
        {'@@locale': 'xx', 'title': 'Aspecto\n', 'joiner': ' e ', 'label': ''},
      ),
      {'@@locale': 'xx', 'title': 'Aspecto', 'joiner': ' e '},
    );
  });

  test('Crowdin source has no duplicate ARB metadata keys', () {
    // Inspect each entry before the decoded map discards repeated keys.
    final seen = <String>{};
    final duplicates = <String>{};
    jsonDecode(
      File('lib/l10n/arb/app_en.arb').readAsStringSync(),
      reviver: (key, value) {
        if (key is String && key.startsWith('@') && !seen.add(key)) {
          duplicates.add(key);
        }
        return value;
      },
    );
    expect(duplicates, isEmpty);
  });

  test('Ukrainian settings and channel labels survive compact generation', () {
    final uk = lookupAppLocalizations(const Locale('uk'));
    final en = lookupAppLocalizations(const Locale('en'));
    for (final (localized, english) in [
      (uk.linkDesktopSettingsTitle, en.linkDesktopSettingsTitle),
      (uk.linkDesktopSettingsSubtitle, en.linkDesktopSettingsSubtitle),
      (uk.settingsSpokenSection, en.settingsSpokenSection),
      (uk.settingsSpokenSubtitle, en.settingsSpokenSubtitle),
      (uk.audioAnalysisChannelNumber(2), en.audioAnalysisChannelNumber(2)),
    ]) {
      expect(localized, isNotEmpty);
      expect(localized, isNot(english));
    }
    expect(uk.audioAnalysisChannelNumber(2), contains('2'));
    expect(uk.settingsPodcastDownloadsSize('12 MB'), contains('12 MB'));
    for (final count in [1, 2, 5, 21, 22]) {
      expect(uk.linkDesktopStatusRunning(count), contains('$count'));
      expect(uk.linkDesktopCatalogSongs(count), contains('$count'));
    }
  });

  test(
    'album and artist counts preserve the actual totals in every locale',
    () {
      for (final locale in filteredSupportedLocales) {
        final l10n = lookupAppLocalizations(locale);
        for (final count in [0, 1, 2, 11, 21, 51, 111, 121]) {
          for (final (text, expected) in [
            (l10n.tracksCount(count), [count]),
            (l10n.queueTrackCount(count), [count]),
            (l10n.albumFooterLength(count, 121), [count, 121]),
            (l10n.libraryArtistAlbumsAndSongs(count, 121), [count, 121]),
          ]) {
            final numbers = RegExp(
              r'\d+',
            ).allMatches(text).map((m) => int.parse(m[0]!));
            expect(numbers, expected, reason: '$locale: $text');
          }
        }
      }
    },
  );

  test('generated supportedLocales matches filteredSupportedLocales', () {
    expect(
      AppLocalizations.supportedLocales.toSet(),
      equals(filteredSupportedLocales.toSet()),
    );
    expect(
      AppLocalizations.supportedLocales.map((locale) => locale.toString()),
      unorderedEquals(filteredLocaleCodes),
    );
  });

  test('translations keep escapes, word order and English fallbacks', () {
    Map<String, dynamic> arb(String code) =>
        jsonDecode(File('lib/l10n/arb/app_$code.arb').readAsStringSync())
            as Map<String, dynamic>;
    final en = arb('en');
    for (final locale in filteredSupportedLocales) {
      final strings = lookupAppLocalizations(locale);
      final values = cleanTranslation(en, arb(locale.toString()));
      for (final (key, value) in [
        ('settingsTitle', strings.settingsTitle),
        ('deviceTransfer', strings.deviceTransfer),
        (
          'trackRedownloadConfirmMessage',
          strings.trackRedownloadConfirmMessage,
        ),
        ('precisePlayerVolumeHint', strings.precisePlayerVolumeHint),
      ]) {
        expect(value, values[key] ?? en[key], reason: '$locale.$key');
      }
      // Some languages put the device first. An argument that resembles a
      // second placeholder must pass through verbatim.
      const args = {'action': r'Move {name}', 'name': r"Max's \$1"};
      final template =
          (values['linkFileActionOn'] ?? en['linkFileActionOn']) as String;
      expect(
        strings.linkFileActionOn(args['action']!, args['name']!),
        template.replaceAllMapped(
          RegExp(r'\{(action|name)\}'),
          (m) => args[m[1]]!,
        ),
        reason: '$locale.linkFileActionOn',
      );
    }
    // A formatting locale does not change the implementation being used.
    final english = AppLocalizationsEn('fr');
    expect(english.localeName, 'fr');
    expect(english.settingsTitle, en['settingsTitle']);
    expect(english.linkFileActionOn('Move', 'A'), 'Move on A');
  });

  test('all active locales and language fallbacks resolve and inherit en', () {
    final en = lookupAppLocalizations(const Locale('en'));
    for (final locale in [
      ...filteredSupportedLocales,
      const Locale('es'),
      const Locale('pt'),
      const Locale('zh'),
    ]) {
      final l10n = lookupAppLocalizations(locale);
      expect(l10n, isA<AppLocalizationsEn>(), reason: '$locale');
      expect(l10n.settingsTitle, isNotEmpty, reason: '$locale');
      expect(
        l10n.libraryLyricsSearchDescription,
        isNotEmpty,
        reason: '$locale',
      );
      expect(l10n.libraryLyricsIndexing(3), isNotEmpty, reason: '$locale');
    }

    // Spot-check that translated locales still emit their localized strings
    // while untranslated keys inherit cleanly from English.
    final id = lookupAppLocalizations(const Locale('id'));
    expect(id.appearanceInterfaceSize, isNot(en.appearanceInterfaceSize));
    final zh = lookupAppLocalizations(const Locale('zh', 'CN'));
    expect(zh.settingsTitle, isNot(en.settingsTitle));
    expect(lookupAppLocalizations(const Locale('zh')).localeName, 'zh_CN');
    expect(
      lookupAppLocalizations(const Locale('zh', 'TW')).localeName,
      'zh_TW',
    );
    final es = lookupAppLocalizations(const Locale('es', 'ES'));
    expect(es.settingsTitle, isNot(en.settingsTitle));
    final pt = lookupAppLocalizations(const Locale('pt', 'PT'));
    expect(pt.settingsTitle, isNot(en.settingsTitle));
  });

  test('Indonesian names a reset in its own words', () {
    final id = lookupAppLocalizations(const Locale('id'));
    for (final text in [
      id.libraryFilterReset,
      id.playbackTempoReset,
      id.autoplayResetLearning,
      id.autoplayResetLearningConfirmTitle,
      id.autoplayResetLearningConfirm,
      id.equalizerResetTitle,
    ]) {
      expect(text, startsWith('Atur ulang'), reason: text);
    }
  });
}
