import 'dart:ui' show Size;

import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/utils/desktop_platform.dart';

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

  test('a phone bar never lists Settings', () {
    debugDesktopPlatformOverride = false;
    addTearDown(() => debugDesktopPlatformOverride = null);
    for (final mornye in [false, true]) {
      for (final showRadio in [false, true]) {
        // Home's profile button opens Settings on every phone.
        expect(
          shellSettingsIsTab(mornye: mornye, showRadio: showRadio, phone: true),
          false,
        );
        for (final showStore in [false, true]) {
          final order = shellTabOrder(
            showRadio: showRadio,
            showStore: showStore,
            settingsTab: false,
          );
          expect(order, isNot(contains(ShellTab.settings)));
          expect(order.length, lessThanOrEqualTo(5));
        }
      }
    }
  });

  test('a tablet bar holds Settings or Radio, never more than five', () {
    debugDesktopPlatformOverride = false;
    addTearDown(() => debugDesktopPlatformOverride = null);
    for (final mornye in [false, true]) {
      for (final showRadio in [false, true]) {
        final settingsTab = shellSettingsIsTab(
          mornye: mornye,
          showRadio: showRadio,
          phone: false,
        );
        // Material lists Settings while Radio is off; Mornye never does.
        expect(settingsTab, !mornye && !showRadio);
        for (final showStore in [false, true]) {
          final order = shellTabOrder(
            showRadio: showRadio,
            showStore: showStore,
            settingsTab: settingsTab,
          );
          expect(order.contains(ShellTab.settings), settingsTab);
          if (settingsTab) expect(order.last, ShellTab.settings);
          expect(order.length, lessThanOrEqualTo(5));
        }
      }
    }
  });

  test('the phone layout ends at a 600 dp shortest side', () {
    expect(shellPhoneLayout(const Size(393, 851)), true);
    expect(shellPhoneLayout(const Size(851, 393)), true);
    expect(shellPhoneLayout(const Size(600, 960)), false);
  });

  test('desktop always lists Settings last', () {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    for (final mornye in [false, true]) {
      for (final showRadio in [false, true]) {
        for (final phone in [false, true]) {
          expect(
            shellSettingsIsTab(
              mornye: mornye,
              showRadio: showRadio,
              phone: phone,
            ),
            true,
          );
        }
      }
    }
    expect(
      shellTabOrder(showRadio: true, showStore: true, settingsTab: true).last,
      ShellTab.settings,
    );
  });
}
