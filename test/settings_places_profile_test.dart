import 'dart:async';

import 'package:flutter/services.dart';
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
import 'package:mornye/screens/settings/places/place_tile.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/screens/settings/places/settings_profile_card.dart';
import 'package:mornye/screens/settings/profile/profile_head.dart';
import 'package:mornye/screens/settings/profile/profile_page.dart';
import 'package:mornye/screens/settings/settings_tab.dart';
import 'package:mornye/services/user_profile_store.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _phone = Size(412, 915);
const _traits = <ProfileTraitFact>[
  (trait: ProfileTrait.nightOwl, share: .4, count: 0, subject: ''),
  (trait: ProfileTrait.explorer, share: 0, count: 12, subject: ''),
];

class _Profile extends UserProfileNotifier {
  _Profile(this.name, this.shape);

  final String name;
  final String? shape;

  @override
  Future<UserProfile> build() async => UserProfile(name: name, shape: shape);
}

Future<void> _pump(
  WidgetTester tester, {
  Size size = _phone,
  String name = 'Ada Lovelace',
  String? shape,
  List<ProfileTraitFact> traits = _traits,
  Locale locale = const Locale('en'),
  double text = 1,
  bool computer = false,
  bool settle = true,
  MaterialMotionTier tier = MaterialMotionTier.flagship,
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
      userProfileProvider.overrideWith(() => _Profile(name, shape)),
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
        builder: (_, child) => MaterialMotionScope(tier: tier, child: child!),
        home: const Scaffold(body: SettingsTab()),
      ),
    ),
  );
  if (settle) await _settle(tester);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 24; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

final _card = find.byType(SettingsProfileCard);
final _avatar = find.descendant(
  of: _card,
  matching: find.byType(ProfileAvatar),
);
final _page = find.byType(ProfilePage);

// Measure the painted outline. The layout box alone hides a change in crop.
Rect _profileCutout(WidgetTester tester, Finder owner) {
  final clip = find.descendant(of: owner, matching: find.byType(ClipPath));
  final box = tester.renderObject<RenderBox>(clip);
  final path = tester.widget<ClipPath>(clip).clipper!.getClip(box.size);
  return MatrixUtils.transformRect(box.getTransformTo(null), path.getBounds());
}

void main() {
  for (final shape in [null, 'circle', 'clover', 'unknown']) {
    testWidgets('profile photo keeps its painted size at the card ($shape)', (
      tester,
    ) async {
      await _pump(tester, shape: shape);
      final card = shape == null || shape == 'unknown'
          ? tester.getRect(_avatar)
          : _profileCutout(tester, _avatar);
      await tester.tap(_card);
      await tester.pump();
      await tester.pump();
      final head = find.byType(ProfileHead);
      final entering = _profileCutout(tester, head);
      await _settle(tester);
      final route = tester.widget<ProfilePage>(_page).route!;
      route.navigator!.pop();
      await tester.pump();
      var leaving = _profileCutout(tester, head);
      for (var i = 0; i < 100 && head.evaluate().isNotEmpty; i++) {
        leaving = _profileCutout(tester, head);
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(head, findsNothing);
      expect(entering.width, closeTo(card.width, .1));
      expect(leaving.width, closeTo(card.width, .3));
      expect((leaving.center - card.center).distance, lessThan(.75));
      expect(tester.widget<SettingsProfileCard>(_card).hidden, isFalse);
    });
  }

  for (final size in [_phone, const Size(800, 1280)]) {
    testWidgets('profile card reopens while the photo is returning on $size', (
      tester,
    ) async {
      await _pump(tester, size: size);
      final spot = tester.getCenter(_avatar);
      await tester.tapAt(spot);
      await _settle(tester);
      for (final until in [.2, .04, .007]) {
        final old = tester.widget<ProfilePage>(_page).route!;
        old.navigator!.pop();
        await tester.pump();
        const frame = Duration(milliseconds: 16);
        for (var i = 0; i < 60 && old.opening.value > until; i++) {
          await tester.pump(frame);
        }
        final before = old.opening.value;
        expect(before, inExclusiveRange(0, until + .001));
        final photo = _profileCutout(tester, find.byType(ProfileHead));
        await tester.tapAt(spot);
        await tester.pump();
        await tester.pump();
        expect(_page, findsOneWidget);
        final next = tester.widget<ProfilePage>(_page).route!;
        expect(next.isCurrent, isTrue);
        expect(next.opening.value, closeTo(before, .001));
        expect(
          _profileCutout(tester, find.byType(ProfileHead)),
          rectMoreOrLessEquals(photo, epsilon: .1),
        );
        await tester.pump(frame);
        expect(next.opening.value, greaterThan(before));
        expect(tester.widget<SettingsProfileCard>(_card).hidden, isTrue);
        await _settle(tester);
        expect(find.byTooltip('Save'), findsNothing);
      }
      tester.widget<ProfilePage>(_page).route!.navigator!.pop();
      await _settle(tester);
      expect(_page, findsNothing);
      expect(tester.widget<SettingsProfileCard>(_card).hidden, isFalse);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('reopening a returning profile keeps the scrolled photo', (
    tester,
  ) async {
    await _pump(tester, size: const Size(360, 568), shape: 'clover');
    final spot = tester.getCenter(_avatar);
    await tester.tapAt(spot);
    await _settle(tester);
    final list = find.descendant(
      of: _page,
      matching: find.byType(CustomScrollView),
    );
    ScrollPosition position() =>
        tester.widget<CustomScrollView>(list.first).controller!.position;
    expect(position().maxScrollExtent, greaterThan(100));
    position().jumpTo(100);
    await tester.pump();
    final route = tester.widget<ProfilePage>(_page).route!;
    route.navigator!.pop();
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(route.opening.value, inExclusiveRange(.1, .4));
    final head = find.byType(ProfileHead);
    final before = _profileCutout(tester, head);
    await tester.tapAt(spot);
    await tester.pump();
    await tester.pump();
    expect(
      _profileCutout(tester, head),
      rectMoreOrLessEquals(before, epsilon: .1),
    );
    expect(position().pixels, closeTo(100, .1));
    await _settle(tester);
    tester.widget<ProfilePage>(_page).route!.navigator!.pop();
    await _settle(tester);
    await tester.tapAt(spot);
    await _settle(tester);
    expect(position().pixels, 0);
  });

  testWidgets('a rapid Back can turn around from a partial profile entrance', (
    tester,
  ) async {
    await _pump(tester, tier: MaterialMotionTier.mid);
    final name = tester.getCenter(find.text('Ada Lovelace'));
    const frame = Duration(milliseconds: 16);
    for (var round = 0; round < 4; round++) {
      await tester.tapAt(name);
      await tester.pump();
      for (var i = 0; i < 5; i++) {
        await tester.pump(frame);
      }
      expect(_page, findsOneWidget);
      final route = tester.widget<ProfilePage>(_page).route!;
      expect(route.isCurrent, isTrue);
      expect(route.opening.value, inExclusiveRange(0, .9));
      await tester.binding.handlePopRoute();
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await tester.pump(frame);
      }
      expect(route.opening.value, inExclusiveRange(0, .35));
    }
    await _settle(tester);
    expect(_page, findsNothing);
    expect(_card.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a covered profile card cannot reopen through the page', (
    tester,
  ) async {
    await _pump(tester);
    final spot = tester.getCenter(_avatar);
    await tester.tapAt(spot);
    await _settle(tester);
    final old = tester.widget<ProfilePage>(_page).route!;
    old.navigator!.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    expect(old.opening.value, greaterThan(.5));
    await tester.tapAt(spot);
    await _settle(tester);
    expect(_page, findsNothing);
    expect(tester.widget<SettingsProfileCard>(_card).hidden, isFalse);
  });

  testWidgets('the card works immediately on return with reduced motion', (
    tester,
  ) async {
    final platform = tester.platformDispatcher;
    addTearDown(platform.clearAccessibilityFeaturesTestValue);
    platform.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    await _pump(tester);
    for (var i = 0; i < 3; i++) {
      await tester.tap(_card);
      await tester.pump();
      await tester.pump();
      final route = tester.widget<ProfilePage>(_page).route!;
      expect(route.opening.value, 1);
      route.navigator!.pop();
      await tester.pump();
      expect(_page, findsNothing);
      expect(tester.widget<SettingsProfileCard>(_card).hidden, isFalse);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a second tap on the profile card cannot press invisible Edit', (
    tester,
  ) async {
    await _pump(tester, size: const Size(800, 1280));
    final spot = tester.getRect(_card).centerRight - const Offset(16, 0);
    await tester.tapAt(spot);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 64));
    final route = tester.widget<ProfilePage>(find.byType(ProfilePage)).route!;
    expect(route.opening.value, lessThan(.5));
    final edit = find.byTooltip('Edit profile');
    expect(tester.getRect(edit).contains(spot), isTrue);
    await tester.tapAt(spot);
    await _settle(tester);
    expect(find.byTooltip('Save'), findsNothing);
    await tester.tap(edit);
    await _settle(tester);
    expect(find.byTooltip('Save').hitTestable(), findsOneWidget);
  });

  testWidgets('the profile photo continues the arriving card fade', (
    tester,
  ) async {
    await _pump(tester, settle: false);
    await tester.pump();
    const frame = Duration(milliseconds: 16);
    for (var i = 0; i < 3; i++) {
      await tester.pump(frame);
    }
    final fade = find.ancestor(
      of: _card,
      matching: find.byType(FadeTransition),
    );
    final before = tester.widget<FadeTransition>(fade.first).opacity.value;
    expect(before, inExclusiveRange(0, 1));
    await tester.tap(_card);
    await tester.pump();
    await tester.pump();
    final picture = find.descendant(
      of: find.byType(ProfileHead),
      matching: find.byType(Opacity),
    );
    double exposure() => tester.widget<Opacity>(picture).opacity;
    expect(exposure(), closeTo(before, .001));
    await tester.pump(frame);
    expect(exposure(), greaterThan(before));
    await _settle(tester);
    expect(exposure(), 1);
  });

  testWidgets('the profile slide back reveals Settings after motion resumes', (
    tester,
  ) async {
    final platform = tester.platformDispatcher;
    addTearDown(platform.clearAccessibilityFeaturesTestValue);
    platform.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      reduceMotion: true,
    );
    await _pump(tester, tier: MaterialMotionTier.low);
    await tester.tap(_card);
    await _settle(tester);
    final route = tester.widget<ProfilePage>(find.byType(ProfilePage)).route!;
    expect(route.slides, isFalse);
    platform.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures();
    await tester.pump();
    route.navigator!.pop();
    await tester.pump();
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(route.slides, isTrue);
    expect(route.animation!.value, inExclusiveRange(0, 1));
    final tile = find.ancestor(
      of: find.byType(PlaceTileBox).first,
      matching: find.byType(FadeTransition),
    );
    expect(tester.widget<FadeTransition>(tile.first).opacity.value, 1);
    expect(tester.widget<SettingsProfileCard>(_card).hidden, isFalse);
    await _settle(tester);
    expect(find.byType(ProfilePage), findsNothing);
  });

  for (final (size, hold) in const [
    (_phone, 64),
    (_phone, 160),
    (Size(800, 1280), 64),
  ]) {
    testWidgets('the profile grows from the pressed photo at $size, $hold ms', (
      tester,
    ) async {
      await _pump(tester, size: size);
      final photo = find.descendant(
        of: _card,
        matching: find.byType(ProfileAvatar),
      );
      final resting = tester.getRect(photo);
      final finger = await tester.startGesture(tester.getCenter(_card));
      await tester.pump();
      for (var elapsed = 8; elapsed <= hold; elapsed += 8) {
        await tester.pump(const Duration(milliseconds: 8));
      }
      final pressed = tester.getRect(photo);
      expect(pressed.width, lessThan(resting.width));
      await finger.up();
      await tester.pump();
      await tester.pump();
      final route = tester.widget<ProfilePage>(find.byType(ProfilePage)).route!;
      expect(route.source, rectMoreOrLessEquals(pressed));
      await tester.pump(const Duration(milliseconds: 16));
      expect(route.source!.width, greaterThanOrEqualTo(pressed.width - .01));
      await _settle(tester);
      route.navigator!.pop();
      await _settle(tester);
      expect(tester.getRect(photo), rectMoreOrLessEquals(resting));
      expect(tester.takeException(), isNull);
    });
  }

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

  for (final size in [_phone, const Size(800, 1280)]) {
    testWidgets('the profile opens with the tick of the places on $size', (
      tester,
    ) async {
      final ticks = <Object?>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'HapticFeedback.vibrate') ticks.add(call.arguments);
        return null;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
      );
      await _pump(tester, size: size);
      final spot = tester.getCenter(_avatar);
      await tester.tapAt(spot);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(ticks, ['HapticFeedbackType.selectionClick']);
      // A second tap opens nothing, so it stays silent.
      await tester.tapAt(spot);
      await _settle(tester);
      expect(_page, findsOneWidget);
      expect(ticks, hasLength(1));
    });
  }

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
