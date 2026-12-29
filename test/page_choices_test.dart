import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/providers/audiobook_provider.dart' show AudiobookSort;
import 'package:mornye/providers/radio_provider.dart';
import 'package:mornye/utils/page_choices.dart';
import 'package:mornye/widgets/audiobooks/audiobook_view_data.dart';
import 'package:mornye/widgets/desktop/track_table.dart';
import 'package:mornye/widgets/radio/radio_services.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    PageChoices.restore(prefs);
  });

  tearDown(PageChoices.debugReset);

  /// A container as a fresh start of the app makes it.
  ProviderContainer start() {
    final container = ProviderContainer(
      overrides: [radioListenerCountryProvider.overrideWithValue('DE')],
    );
    addTearDown(container.dispose);
    return container;
  }

  test('the country of the popular stations outlives a restart', () {
    final first = start();
    expect(first.read(radioPopularCountryCodeProvider), 'DE');
    first.read(radioPopularCountryProvider.notifier).choose('JP');
    expect(start().read(radioPopularCountryCodeProvider), 'JP');

    // Worldwide is a choice of its own.
    first.read(radioPopularCountryProvider.notifier).choose('');
    expect(start().read(radioPopularCountryCodeProvider), '');
  });

  test("the listener's own country goes back to following it", () {
    final first = start();
    final country = first.read(radioPopularCountryProvider.notifier);
    country.choose('JP');
    country.choose('DE');
    expect(first.read(radioPopularCountryProvider), isNull);
    expect(first.read(radioPopularCountryCodeProvider), 'DE');
    expect(start().read(radioPopularCountryProvider), isNull);
  });

  test('the order of the audiobooks outlives a restart', () async {
    final first = start();
    expect(first.read(audiobookSortProvider), AudiobookSort.recent);
    first.read(audiobookSortProvider.notifier).select(AudiobookSort.author);
    expect(start().read(audiobookSortProvider), AudiobookSort.author);

    await prefs.setString('audiobook_sort', 'gone');
    expect(start().read(audiobookSortProvider), AudiobookSort.recent);
  });

  test('how Home last stood outlives a restart', () async {
    expect(PageChoices.homeSections, isNull);
    PageChoices.homeSections = {'mixes': 0, 'quickPlay': 6};
    expect(PageChoices.homeSections, {'mixes': 0, 'quickPlay': 6});

    await prefs.setStringList('home_sections_shown', ['mixes', 'quickPlay:x']);
    expect(PageChoices.homeSections, {'mixes': 0, 'quickPlay': 0});
  });

  test('without a restore the defaults hold and nothing is kept', () {
    PageChoices.debugReset();
    PageChoices.libraryGridExtent = 150;
    PageChoices.miniPlayerLyrics = true;
    expect(PageChoices.libraryGridExtent, isNull);
    expect(PageChoices.miniPlayerLyrics, isFalse);
    expect(prefs.getKeys(), isEmpty);
  });

  test('a table row without a real track number has none', () {
    int? number(int? saved) =>
        TrackTableRow(id: 'a', title: 'A', number: saved).number;
    expect(number(3), 3);
    expect(number(0), isNull);
    expect(number(null), isNull);
  });
}
