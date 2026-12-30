import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/repo/shelf/shelf_extension_page.dart';
import 'package:mornye/screens/repo/shelf/shelf_motion.dart';
import 'package:mornye/screens/repo_tab.dart';

import 'support/pump_frames.dart';
import 'support/shelf_fixture.dart';
import 'support/tooltip_finder.dart';

ShelfMotion _picture(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(ShelfCanvas).last),
).read(shelfMotionProvider);

Future<void> _checkRest(WidgetTester tester, ShelfMotion motion) async {
  final before = motion.picture.clock;
  await pumpFrames(tester, 6);
  expect(motion.isMoving, isFalse);
  expect(motion.picture.clock, before);
}

void main() {
  testWidgets('a picture that scrolled out rests until it returns', (
    tester,
  ) async {
    await pumpShelf(tester, const RepoTab(), still: false);
    await pumpFrames(tester);
    final motion = _picture(tester);
    final list = Scrollable.of(
      tester.element(find.text('North Songs')),
    ).position;
    list.jumpTo(list.maxScrollExtent);
    await tester.pump();
    expect(find.byType(ShelfCanvas), findsNothing);
    await _checkRest(tester, motion);
    list.jumpTo(0);
    await tester.pump();
    final held = motion.picture.clock;
    await pumpFrames(tester, 3);
    expect(motion.picture.clock, greaterThan(held));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final size in [shelfPhone, shelfTablet]) {
    testWidgets('search only rests the picture it covers on $size', (
      tester,
    ) async {
      await pumpShelf(tester, const RepoTab(), size: size, still: false);
      await pumpFrames(tester);
      final motion = _picture(tester);
      await tester.tap(findByTooltip('Search extensions...'));
      await pumpFrames(tester);
      await tester.enterText(find.byType(EditableText), 'nor');
      await tester.pump();
      if (size == shelfPhone) {
        await _checkRest(tester, motion);
      } else {
        final held = motion.picture.clock;
        await pumpFrames(tester, 3);
        expect(motion.picture.clock, greaterThan(held));
      }
      await tester.tap(find.text('North Songs'));
      await pumpFrames(tester);
      expect(find.byType(ShelfExtensionPage), findsOneWidget);
      expect(motion.isMoving, isTrue);
      await tester.binding.handlePopRoute();
      await pumpFrames(tester, 24);
      if (size == shelfPhone) await _checkRest(tester, motion);
      await tester.binding.handlePopRoute();
      await pumpFrames(tester);
      expect(motion.isMoving, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('a folded picture leaves only the detail bar at rest', (
    tester,
  ) async {
    await pumpShelf(tester, const RepoTab(), still: false);
    await pumpFrames(tester);
    final motion = _picture(tester);
    await tester.tap(find.text('North Songs'));
    await pumpFrames(tester, 30);
    final page = find.byType(ShelfExtensionPage);
    final list = find.descendant(
      of: page,
      matching: find.byType(CustomScrollView),
    );
    final scroll = tester
        .widget<CustomScrollView>(list.first)
        .controller!
        .position;
    scroll.jumpTo(scroll.maxScrollExtent);
    await pumpFrames(tester);
    expect(tester.getSize(find.byType(ShelfCanvas).last).height, lessThan(100));
    await _checkRest(tester, motion);
    scroll.jumpTo(0);
    await pumpFrames(tester, 6);
    expect(motion.isMoving, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('motion can be disabled and restored during the drift', (
    tester,
  ) async {
    await pumpShelf(tester, const RepoTab(), still: false);
    await pumpFrames(tester, 44);
    final motion = _picture(tester);
    expect(motion.isMoving, isTrue);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await pumpFrames(tester, 4);
    await _checkRest(tester, motion);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    await pumpFrames(tester, 6);
    expect(motion.isMoving, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
