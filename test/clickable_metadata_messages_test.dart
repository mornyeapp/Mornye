import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/controllers/clickable_metadata.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/mornye_chrome.dart' show MornyeGlassPanel;

Widget _app(
  Locale locale,
  void Function(BuildContext) onPressed, {
  bool mornye = false,
}) => ProviderScope(
  child: MaterialApp(
    theme: mornye ? MornyeTheme.build(Brightness.light) : null,
    locale: locale,
    localizationsDelegates: appLocalizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: Builder(
      builder: (context) => Scaffold(
        body: TextButton(
          onPressed: () => onPressed(context),
          child: const Text('Open'),
        ),
      ),
    ),
  ),
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('keeps a band intact when artist IDs arrive or change', (
    tester,
  ) async {
    for (final ids in [null, 'group', 'group,guest']) {
      final credit = ids == 'group,guest'
          ? 'Above & Beyond, Zoë Johnston'
          : 'Above & Beyond';
      await tester.pumpWidget(
        Directionality(
          textDirection: TextDirection.ltr,
          child: ClickableArtistName(artistName: credit, artistId: ids),
        ),
      );
      expect(
        tester.widget<RichText>(find.byType(RichText)).text.toPlainText(),
        credit,
      );
    }
  });

  testWidgets('an album that cannot be found names it in the app language', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const Locale('es', 'ES'),
        (context) => navigateToAlbum(context, albumName: 'Example Album'),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Álbum información no disponible'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Go to artist on a song without an artist says so', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const Locale('en'),
        (context) => navigateToArtistCredits(context, artistNames: ' '),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.text('Artist information not available'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the message uses the Mornye glass in the Mornye style', (
    tester,
  ) async {
    await tester.pumpWidget(
      _app(
        const Locale('en'),
        (context) => navigateToArtistCredits(context, artistNames: ' '),
        mornye: true,
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final message = find.text('Artist information not available');
    expect(message, findsOneWidget);
    expect(
      find.ancestor(of: message, matching: find.byType(MornyeGlassPanel)),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });
}
