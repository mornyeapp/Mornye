import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/utils/library_sort_order.dart';

void main() {
  const modes = [...librarySortModes, ...librarySongColumnSortModes];

  test('every order is offered once, as it runs or as it starts', () {
    for (final current in modes) {
      final choices = librarySortChoices(modes, current);
      expect(choices, hasLength(modes.length ~/ 2));
      expect(choices, contains(current));
      expect({
        for (final choice in choices) ...{
          librarySortWays(choice).$1,
          librarySortWays(choice).$2,
        },
      }, modes.toSet());
    }
    expect(librarySortChoices(librarySortModes, 'latest'), hasLength(9));
    expect(librarySortChoices(['latest', 'oldest'], 'oldest'), ['oldest']);
  });

  test('one of the two ways of an order goes up', () {
    for (final mode in modes) {
      final (start, turned) = librarySortWays(mode);
      expect(librarySortAscends(start), !librarySortAscends(turned));
    }
    expect(librarySortAscends('latest'), isFalse);
    expect(librarySortAscends('release-oldest'), isTrue);
  });

  test('every language names an order and its two ways', () {
    for (final locale in AppLocalizations.supportedLocales) {
      final l10n = lookupAppLocalizations(locale);
      for (final (first, second) in [
        (l10n.librarySortAddedNewest, l10n.librarySortAddedOldest),
        (l10n.librarySortModifiedNewest, l10n.librarySortModifiedOldest),
        (l10n.libraryFilterSortSizeLargest, l10n.libraryFilterSortSizeSmallest),
        (l10n.searchSortTitleAZ, l10n.searchSortTitleZA),
        (l10n.searchSortArtistAZ, l10n.searchSortArtistZA),
        (l10n.libraryFilterSortAlbumAsc, l10n.libraryFilterSortAlbumDesc),
        (l10n.libraryFilterSortYearAsc, l10n.libraryFilterSortYearDesc),
        (l10n.searchSortDateNewest, l10n.searchSortDateOldest),
        (l10n.libraryFilterSortGenreAsc, l10n.libraryFilterSortGenreDesc),
      ]) {
        final a = splitLibrarySortLabel(first);
        final b = splitLibrarySortLabel(second);
        final reason = '$locale: $first, $second';
        expect(a.name, b.name, reason: reason);
        expect(a.way, isNotNull, reason: reason);
        expect(b.way, allOf(isNotNull, isNot(a.way)), reason: reason);
      }
    }
  });

  test('Italian names the newest release dates as the newest', () {
    final l10n = lookupAppLocalizations(const Locale('it'));
    final way = splitLibrarySortLabel(l10n.librarySortAddedNewest).way;
    expect(splitLibrarySortLabel(l10n.searchSortDateNewest).way, way);
  });
}
