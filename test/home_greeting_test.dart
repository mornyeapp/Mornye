import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/utils/home_greeting.dart';

void main() {
  late AppLocalizations l10n;

  setUpAll(() async {
    l10n = await AppLocalizations.delegate.load(const Locale('en'));
  });

  String at(int hour, {String name = '', int variant = 0}) =>
      homeGreeting(l10n, name: name, hour: hour, variant: variant);

  test('follows the time of day', () {
    expect(at(8), 'Good morning');
    expect(at(13), 'Good afternoon');
    expect(at(18), 'Good evening');
    expect(at(23), 'Good night');
    expect(at(3), 'Good night');
  });

  test('variants rotate within the same part of the day', () {
    final phrases = {for (var i = 0; i < 3; i++) at(8, variant: i)};
    expect(phrases, {'Good morning', 'Rise and shine', 'Fresh start'});
    expect(at(8, variant: 3), at(8));
  });

  test('addresses the profile by first name only', () {
    expect(at(23, name: '  Alex Rivera '), 'Good night, Alex');
    expect(at(23, name: '   '), 'Good night');
  });

  test('an open Home changes its greeting when the part of the day does', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    fakeAsync((time) {
      final start = DateTime(2026, 10, 18, 11, 58);
      debugGreetingClock = () => start.add(time.elapsed);
      addTearDown(() => debugGreetingClock = null);
      final container = ProviderContainer();
      final hours = <int>[];
      container.listen(
        greetingHourProvider,
        (_, hour) => hours.add(hour),
        fireImmediately: true,
      );
      void wait(Duration duration) {
        time.elapse(duration);
        time.flushMicrotasks();
        container.read(greetingHourProvider);
      }

      expect(hours, [5]);
      wait(const Duration(minutes: 1));
      expect(hours, [5]);
      wait(const Duration(minutes: 2));
      expect(hours, [5, 12]);
      wait(const Duration(hours: 5));
      wait(const Duration(hours: 4));
      expect(hours, [5, 12, 17, 21]);
      // The night runs on past midnight.
      wait(const Duration(hours: 5));
      expect(hours, [5, 12, 17, 21]);
      wait(const Duration(hours: 3));
      expect(hours, [5, 12, 17, 21, 5]);
      container.dispose();
    });
  });
}
