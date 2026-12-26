import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/profile_overview_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/user_profile_provider.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts_provider.dart';
import 'package:mornye/screens/settings/places/place_parts.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/places/settings_profile_card.dart';
import 'package:mornye/screens/settings/profile/profile_page.dart';
import 'package:mornye/screens/settings/settings_tab.dart';
import 'package:mornye/services/user_profile_store.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _phone = Size(412, 915);
const _traits = <ProfileTraitFact>[
  (trait: ProfileTrait.nightOwl, share: .4, count: 0, subject: ''),
  (trait: ProfileTrait.explorer, share: 0, count: 12, subject: ''),
];

class _Profile extends UserProfileNotifier {
  _Profile(this.name);

  final String name;

  @override
  Future<UserProfile> build() async => UserProfile(name: name);
}

Future<void> _pump(
  WidgetTester tester, {
  Size size = _phone,
  String name = 'Ada Lovelace',
  List<ProfileTraitFact> traits = _traits,
  Locale locale = const Locale('en'),
  double text = 1,
  bool computer = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final platform = tester.platformDispatcher..textScaleFactorTestValue = text;
  addTearDown(platform.clearAllTestValues);
  if (computer) {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
  }
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(const AppSettings()),
      settingsLinkInUseProvider.overrideWithValue(false),
      pictureSongsProvider.overrideWith((ref) => const []),
      pictureFilesProvider.overrideWith((ref) => const PictureFiles()),
      userProfileProvider.overrideWith(() => _Profile(name)),
      profileTraitsProvider.overrideWith((ref) async => traits),
      profileOverviewProvider.overrideWith(
        (ref) => Completer<ProfileOverview>().future,
      ),
    ],
  );
  addTearDown(container.dispose);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.light(),
        locale: locale,
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: const Scaffold(body: SettingsTab()),
      ),
    ),
  );
  await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 24; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

final _card = find.byType(SettingsProfileCard);

void main() {
  testWidgets('a phone has the profile across the page, over the places', (
    tester,
  ) async {
    await _pump(tester);
    final card = tester.getRect(_card);
    expect(card.left, 16);
    expect(card.right, 412 - 16);
    expect(find.text('Ada Lovelace'), findsOneWidget);
    expect(find.text('Night owl · Explorer'), findsOneWidget);
    final l10n = lookupAppLocalizations(const Locale('en'));
    final first = find.text(SettingsPlace.appearance.title(l10n));
    expect(card.bottom, lessThan(tester.getTopLeft(first).dy));

    await tester.tap(find.text('Ada Lovelace'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    // The photo is on its way, so the card shows its place empty.
    final photo = find.descendant(
      of: _card,
      matching: find.byType(ProfileAvatar),
    );
    final place = find.ancestor(of: photo, matching: find.byType(Opacity));
    expect(tester.widget<Opacity>(place.first).opacity, 0);
    await _settle(tester);
    expect(find.byType(ProfilePage), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('invites those without a name to set the profile up', (
    tester,
  ) async {
    await _pump(tester, name: '', traits: const []);
    final l10n = lookupAppLocalizations(const Locale('en'));
    expect(find.text(l10n.profileSetUp), findsOneWidget);
    expect(find.text(l10n.profileEdit), findsOneWidget);
  });

  for (final (name, size) in const [
    ('a tablet', Size(800, 1280)),
    ('a wide tablet', Size(1280, 800)),
    ('a phone on its side', Size(915, 412)),
  ]) {
    testWidgets('$name has it in the corner, in line with the places', (
      tester,
    ) async {
      await _pump(tester, size: size);
      final card = tester.getRect(_card);
      expect(card.width, lessThanOrEqualTo(SettingsProfileCard.cornerWidth));
      expect(card.right, size.width - (size.height < 600 ? 16 : 24));
      expect(find.text('Ada Lovelace'), findsOneWidget);
      expect(find.text('Night owl'), findsOneWidget);
    });
  }

  testWidgets('a computer keeps the photo, beside the name in its sidebar', (
    tester,
  ) async {
    await _pump(tester, size: const Size(1160, 760), computer: true);
    expect(_card, findsNothing);
    expect(find.byType(ProfileAvatar), findsOneWidget);
    debugDesktopPlatformOverride = null;
  });

  for (final size in const [Size(320, 640), Size(600, 960), Size(640, 360)]) {
    testWidgets('long names in large text fit $size', (tester) async {
      for (final (locale, text) in const [
        (Locale('de'), 2.0),
        (Locale('ru'), 1.3),
        (Locale('ja'), 1.0),
      ]) {
        await _pump(
          tester,
          size: size,
          name: 'Wilhelmina Featherstonehaugh Montgomery',
          locale: locale,
          text: text,
        );
        expect(tester.takeException(), isNull, reason: '$locale');
        final card = tester.getRect(_card);
        expect(card.left, greaterThanOrEqualTo(0));
        expect(card.right, lessThanOrEqualTo(size.width));
      }
    });
  }
}
