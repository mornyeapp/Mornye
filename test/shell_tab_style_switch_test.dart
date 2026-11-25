import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/shell_navigation_service.dart';

void main() {
  test('Radio follows Library, Search follows the Store', () {
    expect(
      shellTabOrder(showRadio: true, showStore: true, settingsTab: false),
      [
        ShellTab.home,
        ShellTab.library,
        ShellTab.radio,
        ShellTab.repository,
        ShellTab.search,
      ],
    );
    expect(
      shellTabOrder(showRadio: false, showStore: false, settingsTab: false),
      [ShellTab.home, ShellTab.library, ShellTab.search],
    );
  });

  test('Settings is the last destination only where it is one', () {
    for (final showRadio in [false, true]) {
      for (final showStore in [false, true]) {
        final desktop = shellTabOrder(
          showRadio: showRadio,
          showStore: showStore,
          settingsTab: true,
        );
        final phone = shellTabOrder(
          showRadio: showRadio,
          showStore: showStore,
          settingsTab: false,
        );
        expect(desktop.last, ShellTab.settings);
        expect(phone, isNot(contains(ShellTab.settings)));
        // Phones, at most five, keep the order desktop lists.
        expect(phone, desktop.sublist(0, desktop.length - 1));
        expect(phone.length, lessThanOrEqualTo(5));
      }
    }
  });
}
