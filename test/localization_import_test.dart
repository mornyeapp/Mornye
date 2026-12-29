import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/constants/language_choices.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/l10n/supported_locales.dart';

void main() {
  test('selectable languages have generated localizations', () async {
    for (final choice in supportedLanguageChoices) {
      if (choice.$1 == 'system') continue;
      final parts = choice.$1.split('_');
      final locale = Locale(parts.first, parts.length == 2 ? parts.last : null);
      expect(AppLocalizations.delegate.isSupported(locale), isTrue);
      final strings = await AppLocalizations.delegate.load(locale);
      expect(strings.settingsTitle, isNotEmpty);
    }
    expect(
      supportedLanguageChoices.map((choice) => choice.$1),
      containsAll(['it', 'vi', 'zh_CN', 'zh_TW']),
    );
  });

  test('Chinese system locales select the expected script', () {
    for (final (requested, region) in [
      (const Locale('zh'), 'CN'),
      (const Locale('zh', 'TW'), 'TW'),
      (const Locale('zh', 'HK'), 'TW'),
      (const Locale('zh', 'MO'), 'TW'),
      (const Locale.fromSubtags(languageCode: 'zh', scriptCode: 'Hant'), 'TW'),
      (
        const Locale.fromSubtags(
          languageCode: 'zh',
          scriptCode: 'Hans',
          countryCode: 'HK',
        ),
        'CN',
      ),
    ]) {
      expect(
        resolveSupportedLocale(requested, filteredSupportedLocales),
        Locale('zh', region),
        reason: requested.toString(),
      );
    }
    expect(appLocalizationsFor('zh_CN').settingsTitle, '设置');
    expect(appLocalizationsFor('zh_TW').settingsTitle, '設定');
    expect(appLocalizationsFor('it').settingsTitle, 'Impostazioni');
  });

  test('imported messages keep device names and real counts', () {
    expect(
      appLocalizationsFor('es_ES').linkPaired('DEVICE'),
      contains('DEVICE'),
    );
    final ru = appLocalizationsFor('ru');
    final uk = appLocalizationsFor('uk');
    for (final count in [1, 2, 5, 11, 21, 22, 51, 101]) {
      for (final label in [
        ru.lyricsPickerLineCount(count),
        ru.linkDownloadQueuedOnDesktop(count, 'DEVICE'),
        ru.lyricsAiClearCacheSubtitle(count),
        ru.listeningRewindPlays(count),
        ru.listeningRewindNewArtistsBody(count),
        uk.playlistsCount(count),
        uk.queuePlaylistCount(count),
        uk.timeMinutesAgo(count),
        uk.lastfmPending(count),
        uk.libraryFindMovedDownloadsResult(count, 0),
      ]) {
        expect(label, contains('$count'), reason: label);
      }
    }
    for (final label in [
      ru.linkSendSending,
      ru.linkTransferPhoneReceiving,
      ru.linkTransferPhoneOffered,
      uk.linkSendSending,
      uk.linkTransferPhoneReceiving,
      uk.linkTransferPhoneOffered,
    ]) {
      expect(label(1, 'TITLE', 'DEVICE'), contains('TITLE'));
      expect(label(21, '', 'DEVICE'), contains('21'));
    }
  });

  test(
    'imported conversion labels keep format and quality arguments',
    () async {
      for (final locale in filteredSupportedLocales) {
        final strings = await AppLocalizations.delegate.load(locale);
        final lossless = strings.trackConvertActionLabelLossless(
          'SOURCE_FORMAT',
          'TARGET_FORMAT',
          'QUALITY',
        );
        final lossy = strings.trackConvertActionLabelLossy(
          'SOURCE_FORMAT',
          'TARGET_FORMAT',
          'BITRATE',
        );
        for (final value in ['SOURCE_FORMAT', 'TARGET_FORMAT', 'QUALITY']) {
          expect(lossless, contains(value), reason: locale.toString());
        }
        for (final value in ['SOURCE_FORMAT', 'TARGET_FORMAT', 'BITRATE']) {
          expect(lossy, contains(value), reason: locale.toString());
        }
      }
    },
  );

  test('duplicate warnings keep only the two count arguments', () async {
    for (final locale in filteredSupportedLocales) {
      final strings = await AppLocalizations.delegate.load(locale);
      final message = strings.duplicatesKeepBestAllMessage(19, 7);
      expect(message, contains('19'), reason: locale.toString());
      expect(message, contains('7'), reason: locale.toString());
    }
  });

  test('paused scan notifications retain the scanned file count', () async {
    for (final locale in filteredSupportedLocales) {
      final strings = await AppLocalizations.delegate.load(locale);
      expect(
        strings.notifLibraryScanPausedBody(37),
        contains('37'),
        reason: locale.toString(),
      );
    }
  });

  for (final (locale, title) in [
    (const Locale('it'), 'Impostazioni'),
    (const Locale('vi'), 'Cài đặt'),
    (const Locale('zh', 'CN'), '设置'),
    (const Locale('zh', 'TW'), '設定'),
  ]) {
    testWidgets('new locale $locale loads through the app delegates', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          supportedLocales: filteredSupportedLocales,
          localizationsDelegates: appLocalizationsDelegates,
          home: Builder(
            builder: (context) => Scaffold(
              body: Text(AppLocalizations.of(context).settingsTitle),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
