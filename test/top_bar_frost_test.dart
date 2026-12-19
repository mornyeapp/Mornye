import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/top_bar_frost.dart';

Widget _app(
  Widget header, {
  bool blur = true,
  ThemeData? theme,
  ScrollController? controller,
}) {
  return ProviderScope(
    overrides: [backdropBlurEnabledProvider.overrideWithValue(blur)],
    child: MaterialApp(
      theme: theme ?? AppTheme.dark(),
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(padding: const EdgeInsets.only(top: 32)),
          child: Scaffold(
            body: CustomScrollView(
              controller: controller,
              slivers: [
                header,
                const SliverToBoxAdapter(child: SizedBox(height: 3000)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

void _phone(WidgetTester tester, {Size size = const Size(1078, 2398)}) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
}

int _filters(WidgetTester tester) =>
    tester.layers.whereType<BackdropFilterLayer>().length;

RenderTopBarFrost _frost(WidgetTester tester) =>
    tester.renderObject<RenderTopBarFrost>(
      find.descendant(
        of: find.byType(TopBarFrost),
        matching: find.byWidgetPredicate(
          (widget) => widget is LeafRenderObjectWidget,
        ),
      ),
    );

final _album = AlbumDetailHeader(
  title: 'Album',
  expandedHeight: 534,
  showTitleInAppBar: false,
  awaitArtwork: false,
  background: const ColoredBox(color: Colors.indigo),
  coverBuilder: (context, size) => const ColoredBox(color: Colors.indigo),
);

void main() {
  testWidgets('a bar outside the app\'s scope stays clear', (tester) async {
    _phone(tester);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    final app = _app(
      const AppSliverHeader.page(title: 'Playback'),
      controller: controller,
    );
    await tester.pumpWidget((app as ProviderScope).child);
    controller.jumpTo(1000);
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(_frost(tester).progress, 1);
    expect(_filters(tester), 0);
  });

  for (final (name, header) in [
    ('page', const AppSliverHeader.page(title: 'Playback') as Widget),
    ('tab root', const AppSliverHeader.tabRoot(title: 'Library')),
    ('collection', _album),
  ]) {
    testWidgets('a $name bar frosts only what passes under it', (tester) async {
      _phone(tester);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_app(header, controller: controller));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.byType(TopBarFrost), findsOneWidget);
      // At rest nothing is under the bar: no filter runs.
      expect(_frost(tester).progress, 0);
      expect(_frost(tester).filtering, isFalse);
      expect(_filters(tester), 0);

      // Comes in with the scroll, not at once.
      var offset = 0.0;
      while (_frost(tester).progress == 0 && offset < 1000) {
        offset += 4;
        controller.jumpTo(offset);
        await tester.pump();
      }
      expect(_frost(tester).progress, inExclusiveRange(0, 0.2));
      expect(_filters(tester), 1);

      controller.jumpTo(1000);
      await tester.pump();
      expect(_frost(tester).progress, 1);
      expect(_frost(tester).filtering, isTrue);
      expect(_filters(tester), 1);

      controller.jumpTo(0);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(_frost(tester).filtering, isFalse);
      expect(_filters(tester), 0);
    });

    testWidgets('without blur a $name bar never filters', (tester) async {
      _phone(tester);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        _app(header, blur: false, controller: controller),
      );
      await tester.pump(const Duration(milliseconds: 500));
      for (final offset in [0.0, 60.0, 200.0, 1000.0]) {
        controller.jumpTo(offset);
        await tester.pump();
        expect(_frost(tester).filtering, isFalse);
        expect(_filters(tester), 0);
      }
      expect(_frost(tester).progress, 1);
    });

    testWidgets('Mornye and tablets keep their $name bar', (tester) async {
      _phone(tester);
      await tester.pumpWidget(
        _app(header, theme: MornyeTheme.build(Brightness.dark)),
      );
      expect(find.byType(TopBarFrost), findsNothing);

      await tester.pumpWidget(const SizedBox());
      // 1455 by 873 points: a tablet.
      _phone(tester, size: const Size(4000, 2400));
      await tester.pumpWidget(_app(header));
      expect(find.byType(TopBarFrost), findsNothing);
    });
  }
}
