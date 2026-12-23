// Hand-maintained list of locales offered in the UI.
// Aim for about 70 percent Crowdin coverage when adding a locale. Italian
// and Traditional Chinese were ready before the source catalog expanded.
// Keep the first region for each language as its default in both lists.

import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/widgets.dart';
import 'package:mornye/l10n/app_localizations.dart';

/// Locales offered in setup and settings.
const List<Locale> filteredSupportedLocales = <Locale>[
  Locale('en'),
  Locale('ko'),
  Locale('fr'),
  Locale('es', 'ES'),
  Locale('de'),
  Locale('uk'),
  Locale('ru'),
  Locale('tr'),
  Locale('id'),
  Locale('it'),
  Locale('pt', 'PT'),
  Locale('ja'),
  Locale('vi'),
  Locale('zh', 'CN'),
  Locale('zh', 'TW'),
];

/// Set of locale codes for quick lookup.
const Set<String> filteredLocaleCodes = <String>{
  'en',
  'ko',
  'fr',
  'es_ES',
  'de',
  'uk',
  'ru',
  'tr',
  'id',
  'it',
  'pt_PT',
  'ja',
  'vi',
  'zh_CN',
  'zh_TW',
};

/// The locale the language setting names, or null to follow the device.
Locale? localeFromSetting(String setting) {
  if (setting == 'system' || setting.isEmpty) return null;
  final parts = setting.split('_');
  return parts.length == 2 ? Locale(parts[0], parts[1]) : Locale(parts[0]);
}

Locale _fallbackLocale(Iterable<Locale> supportedLocales) {
  for (final supportedLocale in supportedLocales) {
    if (supportedLocale.languageCode == 'en') {
      return supportedLocale;
    }
  }
  return supportedLocales.first;
}

/// The supported locale closest to [requestedLocale]: the same language and
/// region, then the same language, then English.
Locale resolveSupportedLocale(
  Locale? requestedLocale,
  Iterable<Locale> supportedLocales,
) {
  if (requestedLocale == null) {
    return _fallbackLocale(supportedLocales);
  }

  var region = requestedLocale.countryCode;
  if (requestedLocale.languageCode == 'zh') {
    region = switch (requestedLocale.scriptCode) {
      'Hans' => 'CN',
      'Hant' => 'TW',
      _ => region == 'HK' || region == 'MO' ? 'TW' : region,
    };
  }

  for (final supportedLocale in supportedLocales) {
    if (supportedLocale.languageCode == requestedLocale.languageCode &&
        supportedLocale.countryCode == region) {
      return supportedLocale;
    }
  }

  for (final supportedLocale in supportedLocales) {
    if (supportedLocale.languageCode == requestedLocale.languageCode) {
      return supportedLocale;
    }
  }

  return _fallbackLocale(supportedLocales);
}

/// The app's strings outside the widget tree, such as for the media browser
/// a car opens while the app is closed, in the language [setting] names.
AppLocalizations appLocalizationsFor(String setting) => lookupAppLocalizations(
  resolveSupportedLocale(
    localeFromSetting(setting) ?? PlatformDispatcher.instance.locale,
    filteredSupportedLocales,
  ),
);
