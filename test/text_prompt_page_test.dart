import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';

import 'support/menu_flow.dart';

void main() {
  late List<String?> names;

  List<ContextMenuAction> rows(BuildContext context) => [
    ContextMenuAction(
      icon: Icons.edit_outlined,
      label: 'Rename',
      kind: MenuKind.asks,
      onSelected: () async => names.add(
        await promptPlaylistName(
          context,
          title: 'Rename playlist',
          confirmLabel: 'Save',
          initialName: 'Tidewater',
        ),
      ),
    ),
    ContextMenuAction(
      icon: Icons.info_outline,
      label: 'Details',
      onSelected: () {},
    ),
  ];

  setUp(() => names = []);

  for (final form in MenuForm.values) {
    testWidgets('a name is asked on a page of the menu (${form.name})', (
      tester,
    ) async {
      await openMenuFlow(
        tester,
        form: form,
        rows: (context, _) => rows(context),
        choose: 'Rename',
      );
      expect(find.text('Rename playlist'), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(openSurfaces(), 1);

      // Back leaves the name as it was, and the menu too.
      await tester.tap(backButton());
      await tester.pumpAndSettle();
      expect(names, [null]);
      expect(find.text('Details').hitTestable(), findsOneWidget);
      expect(openSurfaces(), 1);

      await tester.tap(find.text('Rename').hitTestable());
      await turnPage(tester);
      final field = tester.widget<EditableText>(find.byType(EditableText));
      expect(field.focusNode.hasFocus, isTrue);
      expect(
        field.controller.selection,
        const TextSelection(baseOffset: 0, extentOffset: 9),
      );
      await tester.enterText(find.byType(EditableText), '  ');
      await tester.tap(find.text('Save').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Playlist name is required'), findsOneWidget);
      expect(names, [null]);

      await tester.enterText(find.byType(EditableText), ' Low Tide ');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(names, [null, 'Low Tide']);
      expect(openSurfaces(), 0);
    });
  }

  testWidgets('without a menu the name is a dialog', (tester) async {
    await openMenuFlow(
      tester,
      rows: (context, _) => rows(context),
      menu: false,
    );
    expect(find.byType(AppAlertDialog), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(names, ['Tidewater']);
  });

  testWidgets('Mornye keeps its dialog', (tester) async {
    await openMenuFlow(
      tester,
      rows: (context, _) => rows(context),
      choose: 'Rename',
      mornye: true,
    );
    expect(find.byType(AppAlertDialog), findsOneWidget);
  });
}
