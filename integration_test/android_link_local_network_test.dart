import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mornye/services/link/client/link_local_network.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Link gets the tethering state on each new subscription', (
    tester,
  ) async {
    if (!Platform.isAndroid) return;
    final info = await DeviceInfoPlugin().androidInfo;
    // On a phone, enable a hotspot or USB tethering before starting with
    // --dart-define=MORNYE_TEST_TETHERING=true. No network settings are changed.
    const sharing = bool.fromEnvironment('MORNYE_TEST_TETHERING');
    final changes = linkTetheringChanges();
    for (var attempt = 0; attempt < 2; attempt++) {
      final states = await changes
          .take(1)
          .toList()
          .timeout(const Duration(seconds: 10));
      if (info.version.sdkInt >= 36) {
        expect(states, hasLength(1));
        if (const bool.hasEnvironment('MORNYE_TEST_TETHERING')) {
          expect(states.single, sharing);
        }
      } else {
        expect(states, isEmpty);
        if (sharing) expect(await linkOnLocalNetwork(), isTrue);
      }
    }
  });
}
