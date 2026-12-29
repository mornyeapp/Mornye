import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/batch_progress_dialog.dart';
import 'package:mornye/widgets/picture_sheet/picture_sheet.dart';

Future<BuildContext> _app(
  WidgetTester tester, {
  Size size = const Size(420, 900),
  bool mornye = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(),
      ),
    ),
  );
  return tester.element(find.byType(Scaffold));
}

/// Lets a sheet come or go; its picture never comes to rest.
Future<void> _move(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  for (final (name, size, mornye) in [
    ('phone', const Size(420, 900), false),
    ('tablet', const Size(1180, 820), false),
    ('Mornye phone', const Size(420, 900), true),
  ]) {
    testWidgets('the first item does not push the buttons down ($name)', (
      tester,
    ) async {
      final context = await _app(tester, size: size, mornye: mornye);
      final start = Completer<void>();
      final end = Completer<void>();
      final run = BatchProgressDialog.run<void>(
        context: context,
        title: 'Converting songs',
        total: 12,
        action: (work) async {
          await start.future;
          work.update(current: 1, detail: 'Harbor Lights');
          await end.future;
        },
      );
      await _move(tester);
      final stop = mornye ? find.byType(AppDialogAction) : find.text('Stop');
      final before = tester.getRect(stop);
      expect(find.text('Harbor Lights'), findsNothing);
      start.complete();
      await tester.pump();
      await tester.pump();
      expect(find.text('Harbor Lights'), findsOneWidget);
      expect(tester.getRect(stop), before);
      end.complete();
      await _move(tester);
      await run;
      expect(find.byType(BatchProgressDialog), findsNothing);
      expect(find.byType(PictureSheet), findsNothing);
    });
  }

  for (final incomplete in [false, true]) {
    testWidgets('an open sheet says how it went (incomplete: $incomplete)', (
      tester,
    ) async {
      final context = await _app(tester);
      final end = Completer<void>();
      var told = false;
      var over = false;
      unawaited(
        BatchProgressDialog.run<void>(
          context: context,
          title: 'Converting songs',
          total: 12,
          onTold: () => told = true,
          action: (work) async {
            work.update(current: 12, detail: 'Harbor Lights');
            await end.future;
            work
              ..summary = 'Converted 12 of 12 songs'
              ..incomplete = incomplete;
          },
        ).then((_) => over = true),
      );
      await _move(tester);
      end.complete();
      await _move(tester);
      if (incomplete) {
        // Left to the message of the page, which tells what went wrong.
        expect(find.text('All done'), findsNothing);
      } else {
        expect(find.text('All done'), findsOneWidget);
        expect(find.text('Converted 12 of 12 songs'), findsOneWidget);
        expect(over, isFalse);
        await tester.tap(find.text('Done'));
      }
      await _move(tester);
      expect(over, isTrue);
      expect(told, !incomplete);
      expect(find.byType(PictureSheet), findsNothing);
    });
  }

  testWidgets('the work goes on without its sheet', (tester) async {
    final context = await _app(tester);
    final end = Completer<void>();
    var told = false;
    var over = false;
    unawaited(
      BatchProgressDialog.run<void>(
        context: context,
        title: 'Converting songs',
        total: 12,
        canMinimize: true,
        onTold: () => told = true,
        action: (work) async {
          work.update(current: 3, detail: 'Harbor Lights');
          await end.future;
          work.summary = 'Converted 12 of 12 songs';
        },
      ).then((_) => over = true),
    );
    await _move(tester);
    await tester.tap(find.text('Run in Background'));
    await _move(tester);
    expect(find.byType(PictureSheet), findsNothing);
    expect(over, isFalse);
    end.complete();
    await _move(tester);
    expect(over, isTrue);
    expect(told, isFalse);
  });
}
