import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/widgets/track_detail_actions.dart';

Future<BuildContext> _pumpLocale(WidgetTester tester, Locale locale) async {
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      localizationsDelegates: appLocalizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const SizedBox(),
    ),
  );
  await tester.pumpAndSettle();
  return tester.element(find.byType(SizedBox).first);
}

void main() {
  testWidgets('a release date follows the order of the app language', (
    tester,
  ) async {
    var context = await _pumpLocale(tester, const Locale('en'));
    expect(formatReleaseDate(context, '2019-04-17'), '4/17/2019');
    expect(formatReleaseDate(context, '2019-04'), '4/2019');
    expect(formatReleaseDate(context, '2019'), '2019');

    context = await _pumpLocale(tester, const Locale('de'));
    expect(formatReleaseDate(context, '2019-04-17'), '17.4.2019');
  });

  testWidgets('a date without a known day or month stays in its year', (
    tester,
  ) async {
    final context = await _pumpLocale(tester, const Locale('en'));
    expect(formatReleaseDate(context, '2024-00-00'), '2024');
    expect(formatReleaseDate(context, '2024-05-00'), '5/2024');
    expect(formatLongReleaseDate(context, '2024-00-00'), '2024');
    expect(formatLongReleaseDate(context, '2024-05-00'), 'May 2024');
  });
}
