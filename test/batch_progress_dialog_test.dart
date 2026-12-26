import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/batch_progress_dialog.dart';

void main() {
  for (final (name, size, mornye) in [
    ('phone', const Size(420, 900), false),
    ('tablet', const Size(1180, 820), false),
    ('Mornye phone', const Size(420, 900), true),
  ]) {
    testWidgets('the first item does not push the buttons down ($name)', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.light)
                : AppTheme.light(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const Scaffold(),
          ),
        ),
      );
      final start = Completer<void>();
      final end = Completer<void>();
      final run = BatchProgressDialog.run<void>(
        context: tester.element(find.byType(Scaffold)),
        title: 'Converting songs',
        total: 12,
        action: (work) async {
          await start.future;
          work.update(current: 1, detail: 'Harbor Lights');
          await end.future;
        },
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final cancel = find.byType(AppDialogAction);
      final before = tester.getRect(cancel);
      expect(find.text('Harbor Lights'), findsNothing);
      start.complete();
      await tester.pump();
      await tester.pump();
      expect(find.text('Harbor Lights'), findsOneWidget);
      expect(tester.getRect(cancel), before);
      end.complete();
      await tester.pump(const Duration(seconds: 1));
      await run;
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(BatchProgressDialog), findsNothing);
    });
  }
}
