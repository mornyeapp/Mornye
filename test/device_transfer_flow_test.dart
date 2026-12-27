import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/services/device_folder.dart';
import 'package:mornye/services/playable_media.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/device_transfer_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/menu_flow.dart';

class _Card extends DeviceFolder {
  const _Card() : super('content://example/tree/sd', 'SD card/Music');

  @override
  Future<int?> freeBytes() async => 1024 * 1024 * 1024;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final form in MenuForm.values) {
    testWidgets('a transfer stays in the sheet of its menu (${form.name})', (
      tester,
    ) async {
      await openMenuFlow(
        tester,
        form: form,
        rows: (context, ref) => [
          ContextMenuAction(
            icon: Icons.usb_rounded,
            label: 'To the player',
            kind: MenuKind.send,
            hosted: true,
            onSelected: () => showDeviceTransfer(context, const [
              PlayableMedia(
                id: '1',
                source: '/example/missing.flac',
                title: 'Low Tide',
                artist: 'Harbor',
                album: 'Tidewater',
              ),
            ], pickFolder: (_) async => const _Card()),
          ),
          ContextMenuAction(
            icon: Icons.info_outline,
            label: 'Details',
            onSelected: () {},
          ),
        ],
        choose: 'To the player',
      );
      Future<void> choose(String text) async {
        final row = find.text(text).hitTestable();
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(openSurfaces(), lessThanOrEqualTo(1));
      }

      // The players are a page over the options, which keep what was chosen.
      await choose('Choose a folder on the player or SD card');
      await choose('Player');
      expect(find.text('FiiO X5 II').hitTestable(), findsOneWidget);
      await tester.tap(backButton());
      await tester.pumpAndSettle();
      expect(find.text('SD card/Music').hitTestable(), findsOneWidget);
      await choose('Player');
      await choose('FiiO X5 II');
      expect(find.text('FiiO X5 II').hitTestable(), findsOneWidget);

      await tester.tap(backButton());
      await tester.pumpAndSettle();
      expect(find.text('Details').hitTestable(), findsOneWidget);

      await choose('To the player');
      await choose('Choose a folder on the player or SD card');
      final start = find.text('Transfer').hitTestable();
      await tester.tap(start);
      for (
        var i = 0;
        i < 100 && find.textContaining('Copied 0').evaluate().isEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 50));
        expect(openSurfaces(), lessThanOrEqualTo(1));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      // What came of it is said once the sheet is gone.
      expect(find.textContaining('Copied 0'), findsOneWidget);
      await turnPage(tester);
      expect(openSurfaces(), 0);
      expect(tester.takeException(), isNull);
    });
  }
}
