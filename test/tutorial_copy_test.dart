import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';

void main() {
  group('setup and tutorial copy', () {
    test('uses the current app name and extension-based workflow', () {
      for (final locale in AppLocalizations.supportedLocales) {
        final strings = lookupAppLocalizations(locale);
        final setupTagline = strings.setupDownloadInFlac.toLowerCase();
        final firstTip = strings.tutorialWelcomeTip1.toLowerCase();

        expect(
          strings.tutorialWelcomeTitle,
          contains('Mornye'),
          reason: 'Unexpected app name for $locale',
        );
        expect(strings.appName, 'Mornye', reason: 'App name for $locale');
        expect(
          setupTagline,
          isNot(contains('spotify')),
          reason: 'Provider-specific setup tagline for $locale',
        );
        expect(
          firstTip,
          isNot(anyOf(contains('spotify'), contains('deezer'))),
          reason: 'Provider-specific tutorial tip for $locale',
        );
      }
    });

    test('English and Indonesian describe the current feature set', () {
      final english = lookupAppLocalizations(const Locale('en'));
      final indonesian = lookupAppLocalizations(const Locale('id'));

      expect(english.tutorialWelcomeDesc, contains('extensions'));
      expect(english.tutorialLibraryTip2, contains('built-in player'));
      expect(indonesian.tutorialWelcomeDesc, contains('ekstensi'));
      expect(indonesian.tutorialLibraryTip2, contains('pemutar bawaan'));
    });

    test('English and Indonesian present a music app, not a downloader', () {
      final strings = <String Function(AppLocalizations)>[
        (l) => l.tutorialWelcomeTitle,
        (l) => l.tutorialWelcomeDesc,
        (l) => l.tutorialWelcomeTip1,
        (l) => l.tutorialWelcomeTip2,
        (l) => l.tutorialWelcomeTip3,
        (l) => l.tutorialSearchTitle,
        (l) => l.tutorialSearchDesc,
        (l) => l.tutorialSearchHint,
        (l) => l.tutorialDownloadTitle,
        (l) => l.tutorialDownloadDesc,
        (l) => l.tutorialDownloadCompletedSemantics,
        (l) => l.tutorialDownloadInProgressSemantics,
        (l) => l.tutorialStartDownloadSemantics,
        (l) => l.tutorialLibraryTitle,
        (l) => l.tutorialLibraryDesc,
        (l) => l.tutorialLibraryTip1,
        (l) => l.tutorialLibraryTip2,
        (l) => l.tutorialLibraryTip3,
        (l) => l.tutorialExtensionsTitle,
        (l) => l.tutorialExtensionsDesc,
        (l) => l.tutorialExtensionsTip1,
        (l) => l.tutorialExtensionsTip2,
        (l) => l.tutorialExtensionsTip3,
        (l) => l.tutorialSettingsTitle,
        (l) => l.tutorialSettingsDesc,
        (l) => l.tutorialSettingsTip1,
        (l) => l.tutorialSettingsTip2,
        (l) => l.tutorialSettingsTip3,
        (l) => l.tutorialReadyMessage,
      ];
      // Every tutorial string of the English source is checked.
      final source =
          jsonDecode(File('lib/l10n/arb/app_en.arb').readAsStringSync())
              as Map<String, dynamic>;
      expect(
        source.keys.where((key) => key.startsWith('tutorial')),
        hasLength(strings.length),
      );
      for (final code in ['en', 'id']) {
        final l10n = lookupAppLocalizations(Locale(code));
        for (final read in strings) {
          final text = read(l10n).toLowerCase();
          expect(
            text,
            isNot(anyOf(contains('download'), contains('unduh'))),
            reason: '$code: ${read(l10n)}',
          );
        }
      }
    });
  });
}
