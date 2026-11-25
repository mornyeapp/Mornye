import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/desktop/link_text_input_dialog.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));

/// Pumps past the dialog transitions.
Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 30; i++) {
    await tester.pump(const Duration(milliseconds: 16));
  }
}

void main() {
  for (final mornye in [false, true]) {
    testWidgets(
      '${mornye ? 'Mornye' : 'Material'}: a tap beside the dialog keeps the typed text',
      (tester) async {
        String? result = 'unset';
        await tester.pumpWidget(
          ProviderScope(
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.light)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Builder(
                builder: (context) => Scaffold(
                  body: Center(
                    child: TextButton(
                      onPressed: () async {
                        result = await showLinkTextInputDialog(
                          context,
                          title: 'Device name',
                          label: 'Name',
                          confirmLabel: 'Save',
                        );
                      },
                      child: const Text('open'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open'));
        await _settle(tester);
        await tester.enterText(find.byType(EditableText), 'Studio');
        await tester.tapAt(const Offset(4, 4));
        await _settle(tester);
        expect(find.text('Device name'), findsOneWidget);
        expect(find.text('Studio'), findsOneWidget);
        expect(result, 'unset');

        await tester.tap(find.text(_l10n.dialogCancel));
        await _settle(tester);
        expect(find.text('Device name'), findsNothing);
        expect(result, isNull);
      },
    );
  }
}
