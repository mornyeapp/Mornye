import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/queue_tab.dart';

void main() {
  for (final (locale, month) in [
    (const Locale('en'), 'May'),
    (const Locale('id'), 'Mei'),
  ]) {
    testWidgets('a Library row date follows the app language ($locale)', (
      tester,
    ) async {
      late String text;
      late String day;

      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Builder(
            builder: (context) {
              final date = DateTime(2026, 5, 5, 14, 30);
              text = libraryRowDate(context, date);
              day = libraryRowDate(context, date, time: false);

              return const SizedBox();
            },
          ),
        ),
      );
      expect(text, contains(month));
      expect(text, startsWith(day));
      expect(day, isNot(contains('30')));

      if (locale.languageCode == 'en') expect(text, 'May 5, 14:30');
      expect(tester.takeException(), isNull);
    });
  }
}
