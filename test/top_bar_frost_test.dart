import 'dart:typed_data';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/top_bar_frost.dart';

Widget _app(
  Widget header, {
  bool blur = true,
  ThemeData? theme,
  ScrollController? controller,
  Widget page = const SizedBox(height: 3000),
}) {
  return ProviderScope(
    overrides: [backdropBlurEnabledProvider.overrideWithValue(blur)],
    child: MaterialApp(
      theme: theme ?? AppTheme.dark(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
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
                SliverToBoxAdapter(child: page),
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

/// Light and dark columns, 8 wide each: a blur turns them into one tone.
class _Stripes extends CustomPainter {
  const _Stripes();

  @override
  void paint(Canvas canvas, Size size) {
    final light = Paint()..color = Colors.white;
    for (var x = 0.0; x < size.width; x += 16) {
      canvas.drawRect(Rect.fromLTWH(x, 0, 8, size.height), light);
    }
  }

  @override
  bool shouldRepaint(_Stripes oldDelegate) => false;
}

void main() {
  for (final (name, header, step) in <(String, Widget, double)>[
    (
      'Home',
      const AppSliverHeader.tabRoot(title: 'Good evening', markTitle: 'Home'),
      4,
    ),
    ('collection', _album, 18),
  ]) {
    testWidgets('collapsing $name keeps the frost and its static content', (
      tester,
    ) async {
      _phone(tester);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(_app(header, controller: controller));
      await tester.pumpAndSettle();
      final rebuilds = <String, int>{};
      final previous = debugOnRebuildDirtyWidget;
      debugOnRebuildDirtyWidget = (element, builtOnce) {
        previous?.call(element, builtOnce);
        final widget = element.widget;
        if (widget is TopBarFrost ||
            widget is FlexibleSpaceBar ||
            widget is Text && widget.data == 'Good evening') {
          rebuilds.update(
            widget.runtimeType.toString(),
            (n) => n + 1,
            ifAbsent: () => 1,
          );
        }
      };
      addTearDown(() => debugOnRebuildDirtyWidget = previous);
      for (var frame = 1; frame <= 20; frame++) {
        controller.jumpTo(frame * step);
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(rebuilds, isEmpty);
      expect(_frost(tester).progress, 1);
    });
  }

  testWidgets('the frost thins out under the bar and ends in no line', (
    tester,
  ) async {
    _phone(tester);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(
      _app(
        const AppSliverHeader.page(title: 'Playback'),
        controller: controller,
        page: const CustomPaint(
          painter: _Stripes(),
          size: Size(double.infinity, 3000),
        ),
      ),
    );
    controller.jumpTo(1000);
    await tester.pump();

    const ratio = 2.75;
    const bar = 32 + kToolbarHeight;
    late final ByteData pixels;
    const width = 1078;
    await tester.runAsync(() async {
      final layer = tester.binding.renderViews.first.debugLayer! as OffsetLayer;
      final image = await layer.toImage(
        Offset.zero & const Size(1078, 500),
        pixelRatio: 1,
      );
      pixels = (await image.toByteData())!;
      image.dispose();
    });
    // How far apart a light and a dark column are, in the row at [y].
    double contrast(double y) {
      double tone(double x) {
        final at = ((y * ratio).round() * width + (x * ratio).round()) * 4;
        return (pixels.getUint8(at) +
                pixels.getUint8(at + 1) +
                pixels.getUint8(at + 2)) /
            3;
      }

      return (tone(292) - tone(300)).abs();
    }

    final sharp = contrast(bar + 60);
    expect(sharp, greaterThan(150));
    // Behind the title the columns are one tone.
    expect(contrast(bar - 30), lessThan(sharp * 0.05));
    // Around the bar's edge they come back by degrees.
    final above = contrast(bar - 4);
    final edge = contrast(bar + 5);
    final below = contrast(bar + 16);
    expect(above, greaterThan(sharp * 0.03));
    expect(edge, inExclusiveRange(sharp * 0.25, sharp * 0.75));
    expect(above, lessThan(edge));
    expect(edge, lessThan(below));
    expect(below, lessThan(sharp));
    // Past the thinning the page is as sharp as anywhere.
    expect(
      contrast(bar + TopBarFrost.featherBelow + 2),
      closeTo(sharp, sharp * 0.02),
    );
  });

  // In a faded layer the filter would not see the page: it showed sharp under
  // the bar until the last frame of the fade.
  for (final (name, header) in <(String, Widget Function(Animation<double>))>[
    ('page', (opacity) => AppSliverHeader.page(title: 'P', opacity: opacity)),
    ('tab', (opacity) => AppSliverHeader.tabRoot(title: 'T', opacity: opacity)),
  ]) {
    testWidgets('a $name bar that fades keeps its frost', (tester) async {
      _phone(tester);
      final controller = ScrollController();
      final opacity = AnimationController(vsync: tester, value: 1);
      addTearDown(controller.dispose);
      addTearDown(opacity.dispose);
      await tester.pumpWidget(_app(header(opacity), controller: controller));
      controller.jumpTo(400);
      await tester.pumpAndSettle();
      expect(_filters(tester), 1);
      for (final shown in const [.7, .3, .01]) {
        opacity.value = shown;
        await tester.pump();
        final frost = tester.layers.whereType<BackdropFilterLayer>().single;
        for (Layer? above = frost.parent; above != null; above = above.parent) {
          if (above is OpacityLayer) expect(above.alpha, 255);
        }
        final title = find.ancestor(
          of: find.byType(Text).last,
          matching: find.byType(FadeTransition),
        );
        expect(tester.widget<FadeTransition>(title.first).opacity.value, shown);
      }
      // The page is gone by then, and the filter rests.
      opacity.value = 0;
      await tester.pump();
      expect(_filters(tester), 0);
      opacity.value = 1;
      await tester.pump();
      expect(_filters(tester), 1);
    });
  }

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

  testWidgets('a bar\'s actions wear its back button\'s circle', (
    tester,
  ) async {
    _phone(tester);
    await tester.pumpWidget(
      _app(
        AppSliverHeader.page(
          title: 'Playlist',
          actions: [
            AppIconButton(
              icon: const Icon(Icons.play_arrow_rounded),
              tooltip: 'Play',
              onPressed: () {},
            ),
          ],
        ),
      ),
    );
    // The back button and Play.
    expect(find.byType(AppIconButton), findsNWidgets(2));
    final play = find.byType(AppIconButton).last;
    final tone = AppIconButtonTone.maybeOf(tester.element(play));
    final scheme = Theme.of(tester.element(play)).colorScheme;
    expect(tone, isNotNull);
    expect(tone!.backgroundColor?.resolve({}), scheme.surfaceContainerHighest);
    expect(tone.foregroundColor?.resolve({}), scheme.onSurface);

    // Mornye keeps its plain glyphs.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      _app(
        AppSliverHeader.page(
          title: 'Playlist',
          actions: [
            AppIconButton(
              icon: const Icon(Icons.play_arrow_rounded),
              tooltip: 'Play',
              onPressed: () {},
            ),
          ],
        ),
        theme: MornyeTheme.build(Brightness.dark),
      ),
    );
    expect(find.byType(AppIconButtonTone), findsNothing);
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

    testWidgets('Mornye and TV keep their $name bar', (tester) async {
      _phone(tester);
      await tester.pumpWidget(
        _app(header, theme: MornyeTheme.build(Brightness.dark)),
      );
      expect(find.byType(TopBarFrost), findsNothing);

      await tester.pumpWidget(const SizedBox());
      debugAndroidTvOverride = true;
      addTearDown(() => debugAndroidTvOverride = null);
      _phone(tester, size: const Size(2640, 1485));
      await tester.pumpWidget(_app(header));
      expect(find.byType(TopBarFrost), findsNothing);
    });

    testWidgets('a tablet and a computer frost their $name bar too', (
      tester,
    ) async {
      // 1455 by 873 points: a tablet.
      _phone(tester, size: const Size(4000, 2400));
      await tester.pumpWidget(_app(header));
      expect(find.byType(TopBarFrost), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      debugDesktopPlatformOverride = true;
      addTearDown(() => debugDesktopPlatformOverride = null);
      _phone(tester, size: const Size(3520, 2200));
      await tester.pumpWidget(_app(header));
      expect(find.byType(TopBarFrost), findsOneWidget);
    });
  }
}
