import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/profile_overview_provider.dart';
import 'package:mornye/screens/settings/settings_tab.dart';
import 'package:mornye/services/app_remote_config_service.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/track_card.dart';

import 'package:shared_preferences/shared_preferences.dart';

final _l10n = lookupAppLocalizations(const Locale('en'));

const _transition = Duration(milliseconds: 300);

/// Settings coming in from the side, a translation only, so positions on
/// the page compare during the transition.
Route<void> _settingsRoute() => PageRouteBuilder<void>(
  transitionDuration: _transition,
  reverseTransitionDuration: _transition,
  pageBuilder: (_, _, _) => Scaffold(
    body: SettingsTab(
      remoteConfigService: AppRemoteConfigService(
        client: MockClient((_) async => http.Response('{}', 200)),
      ),
    ),
  ),
  transitionsBuilder: (_, animation, _, child) => SlideTransition(
    position: Tween(
      begin: const Offset(1, 0),
      end: Offset.zero,
    ).animate(animation),
    child: child,
  ),
);

/// Where the first group's heading sits below the search field.
double _gap(WidgetTester tester) =>
    tester.getTopLeft(find.text(_l10n.settingsGroupLookAndSound)).dy -
    tester.getTopLeft(find.byType(TextField)).dy;

void main() {
  testWidgets('the profile card arrow lines up with the rows in Mornye', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          profileTraitsProvider.overrideWith((ref) async => const []),
        ],
        child: MaterialApp(
          navigatorKey: navigator,
          theme: MornyeTheme.build(Brightness.dark),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(),
        ),
      ),
    );
    unawaited(navigator.currentState!.push(_settingsRoute()));
    await tester.pumpAndSettle();

    final card = tester.getRect(find.byType(RowChevron));
    final row = tester.getRect(
      find.descendant(
        of: find.ancestor(
          of: find.text(_l10n.settingsAppearance),
          matching: find.byType(InkWell),
        ),
        matching: find.byWidgetPredicate(
          (widget) =>
              widget is AppIcon && widget.icon == CupertinoIcons.forward,
        ),
      ),
    );
    expect(card.width, row.width);
    expect(card.center.dx, closeTo(row.center.dx, 0.5));
  });

  testWidgets('the profile card reads the traits once Settings has come in', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var reads = 0;
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          profileTraitsProvider.overrideWith((ref) async {
            reads++;
            return const [
              (trait: ProfileTrait.onAStreak, share: 0, count: 12, subject: ''),
            ];
          }),
        ],
        child: MaterialApp(
          navigatorKey: navigator,
          theme: AppTheme.light(),
          locale: const Locale('en'),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const Scaffold(),
        ),
      ),
    );

    unawaited(navigator.currentState!.push(_settingsRoute()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // Halfway in, the card has its plain line and nothing was read.
    expect(reads, 0);
    expect(find.text(_l10n.profileEdit), findsOneWidget);
    final gap = _gap(tester);

    await tester.pumpAndSettle();
    expect(reads, 1);
    expect(find.text(_l10n.profileTraitStreak), findsOneWidget);
    expect(find.text(_l10n.profileEdit), findsNothing);
    // The traits take the reserved line; nothing below moves.
    expect(_gap(tester), gap);

    // A later visit shows the last traits while it comes in.
    navigator.currentState!.pop();
    await tester.pumpAndSettle();
    unawaited(navigator.currentState!.push(_settingsRoute()));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text(_l10n.profileTraitStreak), findsOneWidget);
    expect(reads, 1);
    await tester.pumpAndSettle();
    expect(reads, 2);
    expect(tester.takeException(), isNull);
  });
}
