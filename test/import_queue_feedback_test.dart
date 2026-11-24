import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/track_detail_actions.dart';

void main() {
  for (final mornye in [false, true]) {
    testWidgets('an import that adds nothing says why (mornye: $mornye)', (
      tester,
    ) async {
      late BuildContext messageContext;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: mornye ? MornyeTheme.build(Brightness.light) : ThemeData(),
            builder: (context, child) => AppScaffoldMessenger(child: child!),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Builder(
              builder: (context) {
                messageContext = context;
                return const Scaffold(body: SizedBox.expand());
              },
            ),
          ),
        ),
      );
      showQueuedSnackbar(messageContext, 0, 4);
      await tester.pumpAndSettle();
      expect(
        find.text('All 4 tracks are already downloaded or queued'),
        findsOneWidget,
      );
      expect(find.textContaining('0 added'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
