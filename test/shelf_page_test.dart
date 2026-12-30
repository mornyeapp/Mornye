import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/extension.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/screens/repo/extension_details_screen.dart';
import 'package:mornye/screens/repo/shelf/shelf_ability.dart';
import 'package:mornye/screens/repo/shelf/shelf_extension_page.dart';
import 'package:mornye/screens/repo/shelf/shelf_list.dart';
import 'package:mornye/screens/repo/shelf/shelf_motion.dart';
import 'package:mornye/screens/repo/shelf/shelf_page.dart';
import 'package:mornye/screens/repo/shelf/shelf_parts.dart';
import 'package:mornye/screens/repo_tab.dart';
import 'package:mornye/screens/settings/extension_detail_page.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/connected_tabs.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/extension_row.dart';

import 'support/pump_frames.dart';
import 'support/shelf_fixture.dart';
import 'support/tooltip_finder.dart';

Finder _within(Finder of, Finder matching) =>
    find.descendant(of: of, matching: matching);

ShelfMotion _motion(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(ShelfCanvas).last),
).read(shelfMotionProvider);

double _top(WidgetTester tester, String text) =>
    tester.getTopLeft(find.text(text).last).dy;

void main() {
  testWidgets('what is installed comes first, then what can be added', (
    tester,
  ) async {
    await pumpShelf(tester, const RepoTab(), size: const Size(412, 1600));
    await tester.pumpAndSettle();
    expect(find.byType(ShelfPage), findsOneWidget);
    final order = [
      'On this phone',
      'North Songs',
      'Verse',
      'Weekly',
      'To add',
      'Harbour',
      'Second Line',
      'Quarry',
    ];
    for (var i = 1; i < order.length; i++) {
      expect(_top(tester, order[i - 1]), lessThan(_top(tester, order[i])));
    }
    expect(find.text('1 update is ready'), findsOneWidget);
    expect(find.text('Version 2.1.0 is ready'), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);
    expect(find.text('Needs app version 99.0.0'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final mornye in [false, true]) {
    testWidgets('no form for a repository while the saved ones are read '
        '($mornye)', (tester) async {
      final (repo, _) = await pumpShelf(
        tester,
        const RepoTab(),
        mornye: mornye,
        repo: const RepoState(),
      );
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Add Repository'), findsNothing);
      repo.put(const RepoState(isInitialized: true));
      await tester.pumpAndSettle();
      expect(find.text('Add Repository'), findsWidgets);
    });
  }

  for (final (mornye, saved) in [
    (false, true),
    (false, false),
    (true, true),
    (true, false),
  ]) {
    testWidgets('a desktop store startup failure offers a retry '
        '(mornye=$mornye, saved=$saved)', (tester) async {
      final (repo, _) = await pumpShelf(
        tester,
        const RepoTab(),
        size: shelfComputer,
        computer: true,
        mornye: mornye,
        copies: const [],
        repo: const RepoState(),
      );
      await tester.pump(const Duration(milliseconds: 100));
      if (!mornye) expect(find.byType(ShelfListSkeleton), findsOneWidget);
      final urls = [if (saved) shelfRegistry];
      repo.put(RepoState(registryUrls: urls, error: 'Storage unavailable'));
      await tester.pumpAndSettle();
      expect(find.byType(ShelfListSkeleton), findsNothing);
      expect(find.text('Failed to load repository'), findsOneWidget);
      expect(find.text('Add Repository'), findsNothing);
      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(repo.refreshes, [true]);
      repo.put(
        RepoState(
          isInitialized: true,
          registryUrls: urls,
          extensions: saved ? shelfOffers : const [],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Failed to load repository'), findsNothing);
      expect(find.text(saved ? 'Harbour' : 'Add Repository'), findsWidgets);
    });
  }

  testWidgets('the first extensions come over their placeholders, and the tabs '
      'grow in', (tester) async {
    const loading = RepoState(registryUrls: [shelfRegistry], isLoading: true);
    final (repo, _) = await pumpShelf(
      tester,
      const RepoTab(),
      size: shelfTablet,
      still: false,
      copies: const [],
      repo: loading,
    );
    await tester.pump(const Duration(milliseconds: 500));
    repo.put(
      RepoState(
        isInitialized: true,
        registryUrls: const [shelfRegistry],
        extensions: shelfOffers,
      ),
    );
    double tabs() => tester
        .getSize(
          find
              .ancestor(
                of: find.byType(ConnectedTabs<(ExtensionAbility?,)>),
                matching: find.byType(ClipRect),
              )
              .first,
        )
        .height;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    expect(find.byType(ShelfListSkeleton), findsOneWidget);
    expect(find.text('Harbour'), findsOneWidget);
    final early = tabs();
    await pumpFrames(tester);
    expect(find.byType(ShelfListSkeleton), findsNothing);
    expect(early, lessThan(tabs()));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('what an installed extension has leaves without a jump', (
    tester,
  ) async {
    final (_, installed) = await pumpShelf(
      tester,
      const ExtensionDetailPage(extensionId: 'north-songs'),
      size: const Size(412, 2400),
      still: false,
    );
    await tester.pump(const Duration(seconds: 2));
    double details() => tester.getTopLeft(find.text('Details')).dy;
    final before = details();
    await installed.removeExtension('north-songs');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.text('Connection'), findsOneWidget);
    expect(details(), greaterThan(before - 80));
    await pumpFrames(tester, 40);
    expect(find.text('Connection'), findsNothing);
    expect(details(), lessThan(before - 200));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('options keep their room, unseen, until their values are read', (
    tester,
  ) async {
    await pumpShelf(
      tester,
      const ExtensionDetailPage(extensionId: 'north-songs'),
      size: const Size(412, 2400),
    );
    double details() => tester.getTopLeft(find.text('Details')).dy;
    double shown() => tester
        .widget<AnimatedOpacity>(
          _within(
            find.byType(ExtensionOptions),
            find.byType(AnimatedOpacity),
          ).first,
        )
        .opacity;
    expect(shown(), 0);
    final before = details();
    await tester.pumpAndSettle();
    expect(shown(), 1);
    expect(details(), before);
  });

  testWidgets('a tab leaves only what brings it, and the picture shows it', (
    tester,
  ) async {
    await pumpShelf(tester, const RepoTab(), size: const Size(412, 1600));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lyrics').first);
    await tester.pumpAndSettle();
    expect(_motion(tester).picture.ability, ExtensionAbility.lyrics);
    expect(find.text('North Songs'), findsOneWidget);
    expect(find.text('Second Line'), findsOneWidget);
    expect(find.text('Harbour').hitTestable(), findsNothing);
    expect(find.text('Word by word, while a song plays'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('filtering a held Install away cancels its tap', (tester) async {
    final (repo, _) = await pumpShelf(
      tester,
      const RepoTab(),
      still: false,
      size: const Size(412, 1600),
    );
    await pumpFrames(tester);
    final install = _within(
      find.byKey(const ValueKey('harbour')),
      findByTooltip('Install'),
    );
    final hand = await tester.startGesture(
      tester.getCenter(install.hitTestable()),
    );
    await tester.pump(const Duration(milliseconds: 32));
    await tester.tap(find.text('Lyrics').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    expect(install.hitTestable(), findsNothing);
    await hand.up();
    await pumpFrames(tester);
    expect(repo.installed, isEmpty);
    await tester.tap(find.text('All').first);
    await pumpFrames(tester);
    await tester.tap(install);
    expect(repo.installed.single.$1, 'harbour');
  });

  testWidgets('a row coming back waits for its first visible frame', (
    tester,
  ) async {
    await pumpShelf(
      tester,
      const RepoTab(),
      still: false,
      size: const Size(412, 1600),
    );
    await pumpFrames(tester);
    await tester.tap(find.text('Lyrics').first);
    await pumpFrames(tester, 28);
    await tester.tap(find.text('All').first);
    await tester.pump();
    final row = find.text('Harbour');
    expect(row, findsOneWidget);
    expect(row.hitTestable(), findsNothing);
    await tester.pump(const Duration(microseconds: 8333));
    expect(row.hitTestable(), findsOneWidget);
  });

  testWidgets('filter changes only rebuild frames whose corners change', (
    tester,
  ) async {
    await pumpShelf(
      tester,
      const RepoTab(),
      still: false,
      size: const Size(412, 1600),
    );
    await pumpFrames(tester);
    await tester.tap(find.text('Lyrics').first);
    await tester.pump();
    final rows = ['North Songs', 'Harbour'];
    ExpressivePressable frame(String name) =>
        tester.widget<ExpressivePressable>(
          find
              .ancestor(
                of: find.text(name),
                matching: find.byType(ExpressivePressable),
              )
              .first,
        );
    final before = {for (final name in rows) name: frame(name)};
    final from = _top(tester, 'Second Line');
    var rebuilt = 0;
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(microseconds: 8333));
      for (final name in rows) {
        final next = frame(name);
        if (!identical(before[name], next)) rebuilt++;
        before[name] = next;
      }
    }
    final caught = _top(tester, 'Second Line');
    expect(caught, lessThan(from - 5));
    await tester.tap(find.text('All').first);
    await tester.pump();
    expect(_top(tester, 'Second Line'), closeTo(caught, .1));
    await pumpFrames(tester, 26);
    expect(_top(tester, 'Second Line'), closeTo(from, .1));
    expect(rebuilt, 0);
  });

  testWidgets('a search can bring a row back mid-fade from no matches', (
    tester,
  ) async {
    await pumpShelf(tester, const RepoTab(), still: false);
    await pumpFrames(tester);
    await tester.tap(findByTooltip('Search extensions...'));
    await pumpFrames(tester);
    final field = find.byType(EditableText);
    final name = find.text('North Songs');
    double ink() {
      final paints = tester.widgetList(
        find.ancestor(
          of: name,
          matching: find.byWidgetPredicate(
            (w) => w is Opacity || w is FadeTransition,
          ),
        ),
      );
      return paints.fold<double>(
        1,
        (a, w) =>
            a *
            (w is Opacity ? w.opacity : (w as FadeTransition).opacity.value),
      );
    }

    await tester.enterText(field, 'zzzz');
    await tester.pump();
    await pumpFrames(tester, 2);
    final held = ink();
    expect(held, inExclusiveRange(0.0, 1.0));
    await tester.enterText(field, 'nor');
    await tester.pump();
    expect(ink(), closeTo(held, .001));
    await pumpFrames(tester);
    expect(ink(), 1.0);
    expect(name.hitTestable(), findsOneWidget);
  });

  testWidgets('turning motion off settles changing categories at once', (
    tester,
  ) async {
    await pumpShelf(
      tester,
      const RepoTab(),
      still: false,
      size: const Size(412, 1600),
    );
    await pumpFrames(tester);
    await tester.tap(find.text('Lyrics').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 32));
    expect(find.text('Harbour'), findsOneWidget);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await tester.pump();
    expect(find.text('Harbour'), findsNothing);
    final top = _top(tester, 'Second Line');
    await pumpFrames(tester, 3);
    expect(_top(tester, 'Second Line'), closeTo(top, .1));
  });

  testWidgets('opening one extension leaves other row frames in place', (
    tester,
  ) async {
    await pumpShelf(
      tester,
      const RepoTab(),
      still: false,
      size: const Size(412, 1600),
    );
    await pumpFrames(tester);
    final list = find.byType(ShelfList, skipOffstage: false);
    final other = find
        .ancestor(
          of: find.text('Verse', skipOffstage: false),
          matching: find.byType(ExpressivePressable, skipOffstage: false),
        )
        .first;
    final frame = tester.widget<ExpressivePressable>(other);
    await tester.tap(find.text('North Songs'));
    await tester.pump();
    final handoff = tester.widget<ExpressivePressable>(other);
    await tester.pump(const Duration(milliseconds: 16));
    expect(tester.widget<ShelfList>(list).away, 'north-songs');
    final opened = tester.widget<ExpressivePressable>(other);
    await pumpFrames(tester);
    await tester.binding.handlePopRoute();
    await pumpFrames(tester);
    expect(tester.widget<ShelfList>(list).away, isNull);
    expect(find.text('Verse').hitTestable(), findsOneWidget);
    expect(
      [
        handoff,
        opened,
        tester.widget(other),
      ].where((row) => !identical(row, frame)),
      isEmpty,
    );
  });

  testWidgets('returning to a row shows changed data at the same position', (
    tester,
  ) async {
    final entries = [
      ...shelfOffers,
      for (var i = 0; i < 120; i++) shelfOffer('Sample $i', ['lyrics']),
    ];
    RepoState source(String version) => RepoState(
      isInitialized: true,
      registryUrls: const [shelfRegistry],
      extensions: [
        entries.first.copyWith(version: version),
        ...entries.skip(1),
      ],
    );
    final (repo, _) = await pumpShelf(
      tester,
      const RepoTab(),
      repo: source('2.1.0'),
    );
    await tester.pumpAndSettle();
    final scroll = Scrollable.of(
      tester.element(find.text('North Songs')),
    ).position;
    expect(find.text('Version 2.1.0 is ready'), findsOneWidget);
    repo.put(source('2.2.0'));
    await tester.pumpAndSettle();
    expect(find.text('Version 2.2.0 is ready'), findsOneWidget);
    scroll.jumpTo(scroll.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(find.text('Sample 119').hitTestable(), findsOneWidget);
    expect(find.text('North Songs'), findsNothing);
    repo.put(source('2.3.0'));
    await tester.pumpAndSettle();
    scroll.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.text('Version 2.3.0 is ready'), findsOneWidget);
    await tester.tap(find.text('North Songs'));
    await tester.pumpAndSettle();
    expect(find.byType(ShelfExtensionPage), findsOneWidget);
  });

  testWidgets('a row installs, and the message opens the extension', (
    tester,
  ) async {
    final (repo, _) = await pumpShelf(
      tester,
      const RepoTab(),
      size: const Size(412, 1600),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      _within(find.byKey(const ValueKey('harbour')), findByTooltip('Install')),
    );
    await tester.pumpAndSettle();
    expect(repo.installed.single.$1, 'harbour');
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    expect(find.byType(ShelfExtensionPage), findsOneWidget);
    expect(find.text('Version 3.0.1'), findsOneWidget);
  });

  testWidgets('the picture updates everything that waits', (tester) async {
    final (repo, _) = await pumpShelf(tester, const RepoTab());
    await tester.pumpAndSettle();
    await tester.tap(
      _within(find.byKey(const ValueKey('update-all')), find.text('Update')),
    );
    await tester.pumpAndSettle();
    expect(repo.updated, ['north-songs']);
  });

  testWidgets('search reads names and abilities, and Back ends it', (
    tester,
  ) async {
    await pumpShelf(tester, const RepoTab());
    await tester.pumpAndSettle();
    await tester.tap(findByTooltip('Search extensions...'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText), 'lyr');
    await tester.pumpAndSettle();
    expect(find.text('Second Line').hitTestable(), findsOneWidget);
    expect(find.text('Harbour').hitTestable(), findsNothing);
    await tester.enterText(find.byType(EditableText), 'zzz');
    await tester.pumpAndSettle();
    expect(find.text('No extensions found'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(EditableText), findsNothing);
    expect(find.text('Harbour'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (name, size, computer) in [
    ('phone', shelfPhone, false),
    ('upright tablet', shelfUpright, false),
    ('tablet', shelfTablet, false),
    ('computer', shelfComputer, true),
  ]) {
    testWidgets('an extension opens over the page and hands the picture back '
        '($name)', (tester) async {
      await pumpShelf(
        tester,
        const RepoTab(),
        size: size,
        computer: computer,
        still: false,
      );
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      final before = tester.getRect(find.byType(ShelfCanvas));
      final motion = _motion(tester);
      await tester.tap(find.text('North Songs'));
      await tester.pump();
      for (var i = 0; i < 90; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.takeException(), isNull);
      }
      expect(find.byType(ShelfExtensionPage), findsOneWidget);
      expect(motion.picture.only, 'north-songs');
      final head = tester.getRect(find.byType(ShelfCanvas).last);
      if (size.width > size.height) {
        // The picture stays where it was; the page stands beside it.
        expect(head, before);
        expect(
          tester.getTopLeft(find.text('North Songs').last).dx,
          greaterThan(head.right),
        );
      } else {
        expect(head.topLeft, Offset.zero);
        expect(head.width, size.width);
      }
      await tester.tap(findByTooltip(RegExp('^Back')).last);
      for (var i = 0; i < 90; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(find.byType(ShelfExtensionPage), findsNothing);
      expect(motion.picture.only, isNull);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final size in [shelfPhone, shelfTablet]) {
    testWidgets('a returning extension reopens from its picture on $size', (
      tester,
    ) async {
      await pumpShelf(tester, const RepoTab(), size: size, still: false);
      await pumpFrames(tester);
      final row = find.text('North Songs');
      final spot = tester.getCenter(row);
      final page = find.byType(ShelfExtensionPage);
      final picture = _within(page, find.byType(ShelfCanvas));
      final list = _within(page, find.byType(CustomScrollView));
      ScrollPosition scroll() =>
          tester.widget<CustomScrollView>(list.first).controller!.position;
      await tester.tapAt(spot);
      await tester.pump();
      await pumpFrames(tester);
      scroll().jumpTo(96);
      await pumpFrames(tester);
      final offset = scroll().pixels;
      expect(offset, greaterThan(0));
      const frame = Duration(milliseconds: 16);
      for (final until in [.25, .015]) {
        final route = tester.widget<ShelfExtensionPage>(page).route!;
        route.navigator!.pop();
        await tester.pump();
        for (var i = 0; i < 50 && route.opening.value > until; i++) {
          await tester.pump(frame);
        }
        final before = route.opening.value;
        expect(before, inExclusiveRange(0, until + .001));
        final rect = tester.getRect(picture);
        await tester.tapAt(spot);
        await tester.pump();
        await tester.pump();
        final next = tester.widget<ShelfExtensionPage>(page).route!;
        expect(next.isCurrent, isTrue);
        expect(next.opening.value, closeTo(before, .001));
        expect(
          tester.getRect(picture),
          rectMoreOrLessEquals(rect, epsilon: .1),
        );
        await tester.pump(frame);
        expect(next.opening.value, greaterThan(before));
        await pumpFrames(tester);
        expect(scroll().pixels, closeTo(offset, .1));
        expect(_motion(tester).picture.only, 'north-songs');
      }
      await tester.binding.handlePopRoute();
      await pumpFrames(tester);
      expect(page, findsNothing);
      expect(_motion(tester).picture.only, isNull);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'an obscured Install cannot be tapped under a closing extension',
    (tester) async {
      final (repo, _) = await pumpShelf(
        tester,
        const RepoTab(),
        still: false,
        size: const Size(412, 1600),
      );
      await pumpFrames(tester);
      final install = _within(
        find.byKey(const ValueKey('harbour')),
        findByTooltip('Install'),
      );
      final spot = tester.getCenter(install.hitTestable());
      await tester.tap(find.text('North Songs'));
      await tester.pump();
      await pumpFrames(tester);
      final page = find.byType(ShelfExtensionPage);
      final old = tester.widget<ShelfExtensionPage>(page).route!;
      old.navigator!.pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 48));
      expect(old.opening.value, greaterThan(.6));
      final finger = await tester.startGesture(spot);
      await pumpFrames(tester, 5);
      await finger.up();
      await pumpFrames(tester);
      expect(page, findsNothing);
      expect(repo.installed, isEmpty);
      await tester.tap(install);
      await pumpFrames(tester);
      expect(repo.installed.single.$1, 'harbour');
    },
  );

  testWidgets('the arriving extension only takes a visible Install', (
    tester,
  ) async {
    final (repo, _) = await pumpShelf(
      tester,
      const RepoTab(),
      still: false,
      size: const Size(412, 1600),
    );
    await pumpFrames(tester);
    await tester.tap(find.text('Harbour'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    final install = _within(
      find.byType(ShelfExtensionPage),
      find.text('Install'),
    );
    expect(install, findsOneWidget);
    final spot = tester.getCenter(install);
    expect(install.hitTestable(), findsNothing);
    await tester.tapAt(spot);
    await pumpFrames(tester);
    expect(repo.installed, isEmpty);
    await tester.tap(install);
    await pumpFrames(tester);
    expect(repo.installed.single.$1, 'harbour');
  });

  testWidgets(
    'a switch in an arriving section waits for its first visible frame',
    (tester) async {
      final (_, installed) = await pumpShelf(
        tester,
        const ExtensionDetailPage(extensionId: 'north-songs'),
        still: false,
        size: const Size(412, 1600),
      );
      final toggle = find.byType(AppSwitch).first;
      expect(toggle, findsOneWidget);
      expect(toggle.hitTestable(), findsNothing);
      // At 121 ms the first section after the title has started rising,
      // but its first millisecond still rounds to transparent.
      await tester.pump();
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 8));
      }
      await tester.pump(const Duration(milliseconds: 1));
      expect(toggle.hitTestable(), findsNothing);
      final finger = await tester.startGesture(tester.getCenter(toggle));
      await pumpFrames(tester);
      await finger.up();
      await tester.pump();
      expect(installed.switched, isEmpty);
      await tester.tap(toggle);
      await pumpFrames(tester);
      expect(installed.switched, [('north-songs', false)]);
    },
  );

  testWidgets(
    'an arriving extension moves the actions without rebuilding their fade',
    (tester) async {
      await pumpShelf(
        tester,
        const ExtensionDetailPage(extensionId: 'north-songs'),
        still: false,
        size: const Size(412, 1600),
      );
      final toggle = find.byType(AppSwitch).first;
      await tester.pump();
      await pumpFrames(tester, 4);
      final fades = find.ancestor(
        of: toggle,
        matching: find.byWidgetPredicate(
          (w) => w is Opacity || w is FadeTransition,
        ),
      );
      var seen = tester.widgetList<Widget>(fades).toList();
      expect(seen, isNotEmpty);
      final from = tester.getTopLeft(toggle).dy;
      var replacements = 0;
      for (var tick = 0; tick < 12; tick++) {
        await tester.pump(const Duration(microseconds: 8333));
        final now = tester.widgetList<Widget>(fades).toList();
        for (final (index, fade) in now.indexed) {
          if (index >= seen.length || !identical(fade, seen[index])) {
            replacements++;
          }
        }
        seen = now;
      }
      expect(tester.getTopLeft(toggle).dy, lessThan(from));
      expect(replacements, 0);
    },
  );

  testWidgets('an extension follows one pull and stays open on cancel', (
    tester,
  ) async {
    await pumpShelf(tester, const RepoTab(), still: false);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('North Songs'));
    await tester.pump();
    await pumpFrames(tester);
    final page = find.byType(ShelfExtensionPage);
    final route = tester.widget<ShelfExtensionPage>(page).route!;
    const point = Offset(206, 540);
    final pull = await tester.startGesture(point);
    await pull.moveBy(const Offset(0, 124));
    await tester.pump();
    final held = route.opening.value;
    await pull.cancel();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    final returning = route.opening.value;
    final next = await tester.startGesture(point);
    await next.moveBy(const Offset(0, 120));
    await tester.pump();
    final caught = route.opening.value;
    await next.up();
    await pumpFrames(tester);
    expect(held, inExclusiveRange(.5, 1));
    expect(returning, inExclusiveRange(held, 1));
    expect(caught, lessThan(returning));
    expect(page, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  group('an extension closes without a jump', () {
    Future<void> pumpList(WidgetTester tester) async {
      await pumpShelf(tester, const RepoTab(), still: false);
      await tester.pump(const Duration(seconds: 1));
    }

    Future<void> scroll(WidgetTester tester, double by) async {
      await tester.drag(find.text('North Songs'), Offset(0, -by));
      await tester.pump(const Duration(seconds: 1));
    }

    // What is seen of the picture on the page that is open.
    (Rect, double) head(WidgetTester tester) {
      final canvas = _within(
        find.byType(ShelfExtensionPage),
        find.byType(ShelfCanvas),
      );
      var opacity = 1.0;
      canvas.evaluate().single.visitAncestorElements((element) {
        if (element.widget case final Opacity faded) opacity *= faded.opacity;
        return element.widget is! ShelfExtensionPage;
      });
      return (tester.getRect(canvas), opacity);
    }

    ShelfList list(WidgetTester tester) =>
        tester.widget(find.byType(ShelfList, skipOffstage: false));

    Future<List<(Rect, double)>> frames(WidgetTester tester) async {
      final seen = <(Rect, double)>[];
      for (var i = 0; i < 90; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(tester.takeException(), isNull);
        final open = find.byType(ShelfExtensionPage).evaluate().isNotEmpty;
        // The row has its icon in every frame that does not show the page.
        expect(list(tester).away, open ? isNotNull : isNull);
        if (open) seen.add(head(tester));
      }
      return seen;
    }

    testWidgets('its picture folds away where the list has gone up', (
      tester,
    ) async {
      await pumpList(tester);
      await scroll(tester, 420);
      await tester.tap(find.text('Harbour'));
      final opening = await frames(tester);
      expect(opening.first.$1.height, lessThan(60));
      expect(opening.first.$2, lessThan(.3));
      expect(opening.last.$1.topLeft, Offset.zero);
      expect(opening.last.$2, 1);

      await tester.binding.handlePopRoute();
      final closing = await frames(tester);
      expect(closing.length, greaterThan(10));
      for (final (index, (rect, opacity)) in closing.indexed.skip(1)) {
        expect(rect.height, lessThanOrEqualTo(closing[index - 1].$1.height));
        expect(opacity, lessThanOrEqualTo(closing[index - 1].$2));
      }
      expect(closing.last.$1.height, lessThan(12));
      expect(closing.last.$2, lessThan(.05));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('its picture goes back to what the list left of it', (
      tester,
    ) async {
      await pumpList(tester);
      await scroll(tester, 250);
      final card = tester.getRect(find.byType(ShelfCanvas));
      expect(card.height, inInclusiveRange(20, 200));
      final before = tester.widget<ShelfCanvas>(find.byType(ShelfCanvas));
      await tester.tap(find.text('North Songs'));
      await frames(tester);
      await tester.binding.handlePopRoute();
      final closing = await frames(tester);
      expect(closing.last.$1.height, moreOrLessEquals(card.height, epsilon: 4));
      expect(closing.last.$1.top, moreOrLessEquals(card.top, epsilon: 4));
      expect(
        closing.last.$2,
        moreOrLessEquals((card.height / 70).clamp(0, 1), epsilon: .05),
      );
      final after = tester.widget<ShelfCanvas>(find.byType(ShelfCanvas));
      expect(after.foot, before.foot);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('its picture leaves the search in its place', (tester) async {
      await pumpList(tester);
      await tester.tap(findByTooltip('Search extensions...'));
      for (var i = 0; i < 90; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      await tester.tap(find.text('North Songs'));
      await frames(tester);
      await tester.binding.handlePopRoute();
      final closing = await frames(tester);
      expect(closing.last.$2, lessThan(.05));
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('its bar turns into the picture again', (tester) async {
      await pumpList(tester);
      await tester.tap(find.text('North Songs'));
      await frames(tester);
      await tester.drag(find.text('What it brings'), const Offset(0, -700));
      await tester.pump(const Duration(seconds: 1));
      expect(head(tester).$1.height, lessThan(120));
      await tester.binding.handlePopRoute();
      Iterable<double> covers() => _within(
        find.byType(ShelfExtensionPage),
        find.ancestor(
          of: find.byType(ColoredBox),
          matching: find.byType(Opacity),
        ),
      ).evaluate().map((element) => (element.widget as Opacity).opacity);
      expect(covers(), contains(1));
      final closing = await frames(tester);
      expect(closing.last.$1.height, greaterThan(200));
      expect(closing.last.$2, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  });

  testWidgets('the picture rests once nobody touches the page', (tester) async {
    await pumpShelf(tester, const RepoTab(), still: false);
    await tester.pump(const Duration(seconds: 1));
    final motion = _motion(tester);
    expect(motion.isMoving, isTrue);
    for (var i = 0; i < 700; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(motion.isMoving, isFalse);
    await tester.tapAt(const Offset(20, 60));
    await tester.pump(const Duration(milliseconds: 50));
    expect(motion.isMoving, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('reduced motion shows the picture without moving it', (
    tester,
  ) async {
    await pumpShelf(tester, const RepoTab());
    await tester.pumpAndSettle();
    expect(_motion(tester).isMoving, isFalse);
  });

  testWidgets('an installed extension is switched off and removed', (
    tester,
  ) async {
    final (_, installed) = await pumpShelf(
      tester,
      const ExtensionDetailPage(extensionId: 'north-songs'),
      size: const Size(412, 1800),
    );
    await tester.pumpAndSettle();
    expect(find.text('Version 2.0.3, and 2.1.0 is ready'), findsOneWidget);
    expect(find.text('Update to 2.1.0'), findsOneWidget);
    expect(find.text('Answers in 142 ms'), findsOneWidget);
    expect(find.text('May reach api.example.com'), findsOneWidget);
    expect(find.text('Prefer explicit versions'), findsOneWidget);
    expect(_motion(tester).picture.fillOf('north-songs'), 1);
    await tester.tap(find.byType(AppSwitch).first);
    await tester.pumpAndSettle();
    expect(installed.switched, [('north-songs', false)]);
    expect(find.text('Switched off'), findsOneWidget);
    // It sleeps in the picture like one that is not here.
    expect(_motion(tester).picture.fillOf('north-songs'), 0);

    await tester.tap(find.byKey(const ValueKey('remove')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(installed.removed, ['north-songs']);
    expect(find.text('North Songs removed'), findsOneWidget);
    // Its repository still has it: the page offers it again.
    expect(find.text('Install'), findsOneWidget);
    expect(find.byKey(const ValueKey('remove')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an extension from a file leaves with its page', (tester) async {
    final own = shelfCopy(shelfOffer('Own Work', ['lyrics']), lyrics: true);
    await pumpShelf(
      tester,
      Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    const ExtensionDetailPage(extensionId: 'own-work'),
              ),
            ),
            child: const Text('Go'),
          ),
        ),
      ),
      copies: [own],
    );
    await tester.tap(find.text('Go'));
    await tester.pumpAndSettle();
    expect(find.byType(ShelfExtensionPage), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('remove')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    expect(find.byType(ShelfExtensionPage), findsNothing);
    expect(find.text('Own Work removed'), findsOneWidget);
  });

  testWidgets('tapping what an extension brings shows it in the picture', (
    tester,
  ) async {
    await pumpShelf(
      tester,
      const ExtensionDetailPage(extensionId: 'north-songs'),
      size: const Size(412, 1800),
    );
    await tester.pumpAndSettle();
    expect(find.text('Finds and downloads songs'), findsNWidgets(2));
    await tester.tap(find.text('Brings lyrics for your songs'));
    await tester.pumpAndSettle();
    expect(_motion(tester).picture.ability, ExtensionAbility.lyrics);
    expect(find.text('Brings lyrics for your songs'), findsNWidgets(2));
  });

  testWidgets('a service that does not answer is asked again', (tester) async {
    final (_, installed) = await pumpShelf(
      tester,
      const RepoTab(),
      size: const Size(412, 1600),
      health: const {'verse': ExtensionHealthStatus(status: 'offline')},
    );
    await tester.pumpAndSettle();
    expect(find.text('Not answering'), findsOneWidget);
    await tester.tap(find.text('Check'));
    await tester.pumpAndSettle();
    expect(installed.asked, ['verse']);
    await tester.tap(find.text('Verse'));
    await tester.pumpAndSettle();
    expect(find.text('Its service is not answering'), findsOneWidget);
    await tester.tap(find.text('Check again'));
    await tester.pumpAndSettle();
    expect(installed.asked, ['verse', 'verse']);
  });

  for (final (from, to) in [
    (shelfTablet, shelfUpright),
    (shelfUpright, shelfTablet),
  ]) {
    testWidgets('a tablet turns under the page, from $from', (tester) async {
      await pumpShelf(tester, const RepoTab(), size: from);
      await tester.pumpAndSettle();
      await tester.tap(find.text('North Songs').first);
      await tester.pumpAndSettle();
      tester.view.physicalSize = to;
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('What it brings').hitTestable(), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Weekly').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('the search opens with the keyboard', (tester) async {
    await pumpShelf(
      tester,
      const RepoTab(),
      still: false,
      padding: const EdgeInsets.only(top: 32, bottom: 24),
    );
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.byTooltip('Search extensions...').first);
    for (var i = 0; i < 90; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(tester.testTextInput.isVisible, isTrue);
    tester.testTextInput.enterText('harb');
    for (var i = 0; i < 60; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(find.text('Harbour').hitTestable(), findsOneWidget);
    expect(find.text('Weekly').hitTestable(), findsNothing);
  });

  testWidgets('many addresses are one row that opens', (tester) async {
    final names = [for (var i = 0; i < 9; i++) 'api$i.example.com'];
    await pumpShelf(
      tester,
      const ExtensionDetailPage(extensionId: 'verse'),
      size: const Size(412, 2400),
      copies: [
        shelfCopy(
          shelfVerse,
          permissions: [
            for (final name in names) 'network:$name',
            'storage:enabled',
          ],
        ),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.text('May reach 9 addresses'), findsOneWidget);
    expect(find.textContaining('May reach api'), findsNothing);
    expect(find.text('May keep data of its own'), findsOneWidget);
    final list = find.text(names.join(', '));
    final folded = tester.getSize(list).height;
    await tester.tap(find.byKey(const ValueKey('addresses')));
    await tester.pumpAndSettle();
    expect(tester.getSize(list).height, greaterThan(folded * 2));
    expect(tester.takeException(), isNull);
  });

  testWidgets('one that could not start says so and can try again', (
    tester,
  ) async {
    final (_, installed) = await pumpShelf(
      tester,
      const RepoTab(),
      size: const Size(412, 1600),
      copies: [
        // The backend switches off what it could not start.
        shelfCopy(
          shelfVerse,
          enabled: false,
          status: 'error',
          error: 'storage unavailable',
        ),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.text('Could not start'), findsOneWidget);
    expect(find.text('Off'), findsNothing);
    await tester.tap(find.text('Verse'));
    await tester.pumpAndSettle();
    expect(find.byType(ErrorCard), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('retry')));
    await tester.pumpAndSettle();
    expect(installed.switched, [('verse', true)]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an extension installs from the repository that was picked', (
    tester,
  ) async {
    const other = 'https://example.org/registry.json';
    final here = shelfOffer('Harbour', ['download'], version: '3.0.1');
    final there = here.copyWith(
      registryUrl: other,
      registryName: 'Other Repository',
    );
    final offer = here.copyWith(sources: [here, there]);
    final (repo, _) = await pumpShelf(
      tester,
      ExtensionDetailsScreen(extension: offer),
      size: const Size(412, 1400),
      repo: RepoState(
        isInitialized: true,
        registryUrls: const [shelfRegistry, other],
        extensions: [offer],
      ),
      copies: const [],
    );
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('store-extension-repository'));
    expect(_within(row, find.text('Example Repository')), findsOneWidget);
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Other Repository').last);
    await tester.pumpAndSettle();
    expect(_within(row, find.text('Other Repository')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('install')));
    await tester.pumpAndSettle();
    expect(repo.installed, [('harbour', other)]);
  });

  testWidgets('an extension for a newer app cannot be installed', (
    tester,
  ) async {
    final (repo, _) = await pumpShelf(
      tester,
      ExtensionDetailsScreen(extension: shelfOffers.last),
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('store-requires-newer-app')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('install')));
    await tester.pumpAndSettle();
    expect(repo.installed, isEmpty);
  });

  testWidgets('the first repository says why nothing was added', (
    tester,
  ) async {
    await pumpShelf(
      tester,
      const RepoTab(),
      repo: const RepoState(isInitialized: true),
      copies: const [],
    );
    await tester.pumpAndSettle();
    expect(findByTooltip('Repositories'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('repository-add')));
    await tester.pumpAndSettle();
    expect(find.text('Enter the repository address first'), findsOneWidget);
    await tester.enterText(find.byType(EditableText), 'example');
    await tester.pumpAndSettle();
    expect(find.text('Enter the repository address first'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('repository-add')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('This is not a repository address'),
      findsOneWidget,
    );
  });

  testWidgets('a computer searches in its toolbar and points at the picture', (
    tester,
  ) async {
    await pumpShelf(
      tester,
      const RepoTab(),
      size: shelfComputer,
      computer: true,
    );
    await tester.pumpAndSettle();
    final field = find.byKey(const ValueKey('store-toolbar-search'));
    await tester.tap(field, kind: PointerDeviceKind.mouse);
    await tester.enterText(_within(field, find.byType(EditableText)), 'sleeve');
    await tester.pumpAndSettle();
    expect(find.text('Sleeve').hitTestable(), findsOneWidget);
    expect(find.text('Harbour').hitTestable(), findsNothing);
    await tester.tap(findByTooltip('Clear'), kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();

    final mouse = TestPointer(1, PointerDeviceKind.mouse);
    await tester.sendEventToBinding(
      mouse.hover(tester.getCenter(find.text('Verse'))),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(_motion(tester).picture.hovered, 'verse');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  for (final locale in const [
    Locale('de'),
    Locale('ru'),
    Locale('id'),
    Locale('ja'),
  ]) {
    testWidgets('small screens and large text fit ($locale)', (tester) async {
      await pumpShelf(
        tester,
        const RepoTab(),
        size: const Size(320, 640),
        text: 2,
        locale: locale,
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(find.text('North Songs'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('North Songs'));
      await tester.pumpAndSettle();
      expect(find.byType(ShelfExtensionPage), findsOneWidget);
      await tester.drag(
        find.byType(CustomScrollView).last,
        const Offset(0, -2000),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('what ends a caption fades away, also without a key', (
    tester,
  ) async {
    Widget caption(Widget? trailing) => ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: ShelfCaption(line: 'Line', trailing: trailing),
        ),
      ),
    );
    await tester.pumpWidget(caption(const Text('End')));
    await tester.pumpWidget(caption(null));
    await tester.pump(const Duration(milliseconds: 16));
    expect(find.text('End'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('End'), findsNothing);
  });

  testWidgets('Mornye keeps the store it had', (tester) async {
    await pumpShelf(tester, const RepoTab(), mornye: true);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(ShelfPage), findsNothing);
    expect(find.byType(ExtensionRow), findsWidgets);
    expect(find.byType(ShelfIconBox), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
