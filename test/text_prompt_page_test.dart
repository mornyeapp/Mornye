import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_text_field.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/playlist_picker_sheet.dart';
import 'package:mornye/widgets/sheet_pages.dart';
import 'package:mornye/widgets/text_prompt_page.dart';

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

  testWidgets('a typed name is left without a question', (tester) async {
    await openMenuFlow(
      tester,
      rows: (context, _) => rows(context),
      choose: 'Rename',
    );
    await tester.enterText(find.byType(EditableText), 'Low Tide');
    await tester.tap(backButton());
    await tester.pumpAndSettle();
    expect(names, [null]);
    expect(find.text('Details').hitTestable(), findsOneWidget);
  });

  testWidgets('a typed note is not lost without a question', (tester) async {
    await openMenuFlow(
      tester,
      rows: (_, _) => [
        ContextMenuAction(
          icon: Icons.edit_outlined,
          label: 'Edit note',
          kind: MenuKind.asks,
          onSelected: () async => names.add(
            await SheetPagesController.takeOver<String>(
              (_) => const TextPromptPage(
                title: 'Edit note',
                confirmLabel: 'Save',
                maxLines: 3,
              ),
            ),
          ),
        ),
        ...rows(tester.element(find.text('Open'))),
      ],
      choose: 'Edit note',
    );
    await tester.enterText(find.byType(EditableText), 'Low Tide');
    await tester.pumpAndSettle();
    for (final leave in [
      () => tester.tap(backButton()),
      () => tester.tapAt(const Offset(200, 20)),
      () => tester.binding.handlePopRoute(),
    ]) {
      await leave();
      await tester.pumpAndSettle();
      expect(find.text('Discard Changes?'), findsOneWidget);
      await tester.tap(find.text('Cancel').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Low Tide'), findsOneWidget);
    }
    expect(names, isEmpty);

    await tester.tap(backButton());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard').hitTestable());
    await tester.pumpAndSettle();
    expect(names, [null]);
    expect(find.text('Details').hitTestable(), findsOneWidget);
  });

  testWidgets('the button is small in a dialog and wide under a thumb', (
    tester,
  ) async {
    for (final (form, wide) in [
      (MenuForm.computer, false),
      (MenuForm.phone, true),
    ]) {
      await openMenuFlow(
        tester,
        form: form,
        menu: false,
        rows: (context, _) => [
          ContextMenuAction(
            icon: Icons.edit_outlined,
            label: 'Rename',
            onSelected: () => SheetFlow.run(
              context,
              (flow) => flow
                  .step<String>(
                    (_) => const TextPromptPage(
                      title: 'Rename playlist',
                      confirmLabel: 'Save',
                    ),
                  )
                  .ask(),
            ),
          ),
        ],
      );
      final button = tester.getRect(find.widgetWithText(FilledButton, 'Save'));
      final field = tester.getRect(find.byType(AppTextField));
      expect(button.right, moreOrLessEquals(field.right, epsilon: 1));
      expect(button.width > field.width / 2, wide);
      await tester.pumpWidget(const SizedBox());
    }
  });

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
