import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/rendering.dart'
    show RenderRepaintBoundary, ShaderMaskLayer;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/screens/repo/shelf/shelf_list.dart';
import 'package:mornye/screens/repo_tab.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/decorative_phase.dart';
import 'package:mornye/widgets/extension_row.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/track_card.dart';

class _LoadingRepo extends RepoNotifier {
  @override
  RepoState build() => const RepoState(
    isLoading: true,
    isInitialized: true,
    registryUrls: ['https://example.invalid/registry.json'],
  );

  @override
  Future<void> initialize(String cacheDir) async {}
}

/// The filled row surfaces under [skeleton], top to bottom.
List<(Rect, BoxDecoration)> _filledRows(WidgetTester tester, Type skeleton) {
  final context = tester.element(find.byType(skeleton));
  final fill = settingsGroupColor(context);
  return [
    for (final element
        in find
            .descendant(
              of: find.byType(skeleton),
              matching: find.byType(DecoratedBox),
            )
            .evaluate())
      if ((element.widget as DecoratedBox).decoration
          case final BoxDecoration decoration when decoration.color == fill)
        (tester.getRect(find.byWidget(element.widget)), decoration),
  ];
}

Future<Uint8List> _pixels(WidgetTester tester, Key key) async {
  final box = tester.renderObject<RenderRepaintBoundary>(find.byKey(key));
  return (await tester.runAsync(() async {
    final image = await box.toImage();
    try {
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      return data!.buffer.asUint8List();
    } finally {
      image.dispose();
    }
  }))!;
}

void main() {
  testWidgets('phone album placeholders share one sweep across aligned rows', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark(),
        home: const Scaffold(body: AlbumTrackListSkeleton(itemCount: 8)),
      ),
    );

    final rows = _filledRows(tester, AlbumTrackListSkeleton);
    final numbers = find.byWidgetPredicate(
      (widget) =>
          widget is SkeletonBox && widget.width == 16 && widget.height == 14,
    );
    expect(rows, hasLength(8));
    expect(numbers, findsNWidgets(rows.length));
    for (final (index, (rect, _)) in rows.indexed) {
      expect(tester.getCenter(numbers.at(index)).dy, rect.center.dy);
    }

    expect(tester.layers.whereType<ShaderMaskLayer>(), isEmpty);
    expect(DecorativePhase.debugClockRunning, isTrue);
    final marker = find.descendant(
      of: numbers.first,
      matching: find.byType(DecoratedBox),
    );
    final box = tester.widget<DecoratedBox>(marker);
    final size = tester.getSize(marker);
    expect(box.decoration.hitTest(size, Offset.zero), isFalse);
    expect(box.decoration.hitTest(size, size.center(Offset.zero)), isTrue);
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.widget(marker), same(box));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    expect(tester.layers.whereType<ShaderMaskLayer>(), isEmpty);
    expect(DecorativePhase.debugClockRunning, isFalse);
    expect(numbers, findsNWidgets(rows.length));
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Mornye song placeholders pause without moving the rows', (
    tester,
  ) async {
    final theme = MornyeTheme.build(Brightness.light);
    Widget app({bool visible = true, bool reduced = false}) => MaterialApp(
      theme: theme,
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: TickerMode(
          enabled: visible,
          child: const Scaffold(body: AlbumTrackListSkeleton()),
        ),
      ),
    );
    final numbers = find.byWidgetPredicate(
      (widget) =>
          widget is SkeletonBox && widget.width == 14 && widget.height == 16,
    );
    await tester.pumpWidget(app());
    expect(numbers, findsNWidgets(10));
    expect(tester.layers.whereType<ShaderMaskLayer>(), isEmpty);
    expect(DecorativePhase.debugClockRunning, isTrue);
    final last = tester.getRect(numbers.last);
    final boxes = find.descendant(
      of: find.byType(SkeletonBox),
      matching: find.byType(DecoratedBox),
    );
    final original = tester.widgetList<DecoratedBox>(boxes).toList();
    expect(original, isNotEmpty);
    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.widgetList(boxes), orderedEquals(original));

    await tester.pumpWidget(app(visible: false));
    expect(DecorativePhase.debugClockRunning, isFalse);
    expect(tester.widgetList(boxes), orderedEquals(original));
    await tester.pumpWidget(app());
    expect(DecorativePhase.debugClockRunning, isTrue);
    expect(tester.widgetList(boxes), orderedEquals(original));
    await tester.pumpWidget(app(reduced: true));
    expect(DecorativePhase.debugClockRunning, isFalse);
    expect(
      tester.widget<DecoratedBox>(boxes.first).decoration,
      isA<BoxDecoration>(),
    );
    expect(tester.getRect(numbers.last), last);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (skeleton, direction, mornye) in const [
    (AlbumTrackListSkeleton(itemCount: 3), TextDirection.ltr, false),
    (TrackListSkeleton(itemCount: 3), TextDirection.rtl, false),
    (AlbumTrackListSkeleton(itemCount: 3), TextDirection.ltr, true),
    (TrackListSkeleton(itemCount: 3), TextDirection.rtl, true),
  ]) {
    final style = mornye ? 'Mornye' : 'Material';
    final name = '$style ${skeleton.runtimeType}';
    testWidgets('$name sweep matches the mask as it moves', (tester) async {
      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final light = direction == TextDirection.ltr;
      final theme = mornye
          ? MornyeTheme.build(light ? Brightness.light : Brightness.dark)
          : light
          ? AppTheme.light()
          : AppTheme.dark();
      Widget app(Widget child) => MaterialApp(
        theme: theme,
        home: Directionality(
          textDirection: direction,
          child: Scaffold(body: child),
        ),
      );
      await tester.pumpWidget(app(skeleton));
      final run = find.byType(ShimmerLoading);
      final sweep = tester.widget<ShimmerLoading>(run);
      final size = tester.getSize(run);
      await tester.pumpWidget(const SizedBox.shrink());
      const direct = ValueKey('direct');
      const masked = ValueKey('masked');
      // Mornye's round preview buttons have antialiased edges. Compare
      // them on the same surface as the collection page.
      Widget sample(Key key, Widget child) => RepaintBoundary(
        key: key,
        child: SizedBox.fromSize(
          size: size,
          child: mornye
              ? ColoredBox(color: theme.colorScheme.surface, child: child)
              : child,
        ),
      );
      await tester.pumpWidget(
        app(
          Stack(
            children: [
              sample(direct, sweep),
              sample(
                masked,
                ShimmerLoading(surface: sweep.surface, child: sweep.child),
              ),
            ],
          ),
        ),
      );
      expect(tester.layers.whereType<ShaderMaskLayer>(), hasLength(1));
      Uint8List? previous;
      for (var i = 0; i < 4; i++) {
        await tester.pump(const Duration(milliseconds: 238));
        final actual = await _pixels(tester, direct);
        final expected = await _pixels(tester, masked);
        expect(actual.length, expected.length);
        var changed = 0;
        var worst = 0;
        for (var j = 0; j < actual.length; j++) {
          final difference = (actual[j] - expected[j]).abs();
          if (difference > worst) worst = difference;
          if (previous != null && previous[j] != actual[j]) changed++;
        }
        expect(worst, lessThanOrEqualTo(2));
        if (previous != null) expect(changed, greaterThan(100));
        previous = actual;
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final skeleton in const <Widget>[
    TrackListSkeleton(itemCount: 3),
    AlbumTrackListSkeleton(itemCount: 3),
    ArtistScreenSkeleton(showCoverHeader: false),
  ]) {
    testWidgets('${skeleton.runtimeType} rows are one connected filled run', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        // Light, where a placeholder box is darker than the row fill.
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: skeleton),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      final rows = _filledRows(tester, skeleton.runtimeType);
      expect(rows.length, skeleton is ArtistScreenSkeleton ? 5 : 3);
      // Inset from the page edge, 2dp apart, large corners at the ends only.
      final context = tester.element(find.byType(skeleton.runtimeType));
      final outer = Radius.circular(context.tokens.radiusCard);
      for (final (index, (rect, decoration)) in rows.indexed) {
        expect(rect.left, 16);
        expect(rect.right, 400 - 16);
        if (index > 0) expect(rect.top - rows[index - 1].$1.bottom, 2);
        final radius = decoration.borderRadius! as BorderRadius;
        expect(radius.topLeft == outer, index == 0);
        expect(radius.bottomLeft == outer, index == rows.length - 1);
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('a Material phone loads song rows as tall as its loaded ones', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // A collection's loaded song row: the compact cover and two lines.
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Column(
            children: [
              for (var index = 0; index < 3; index++)
                TrackCardSegment.at(
                  index: index,
                  count: 3,
                  child: TrackCard(
                    style: TrackCardStyle.filled,
                    leading: const SizedBox.square(dimension: 48),
                    leadingArtwork: true,
                    title: 'Song',
                    subtitle: const Text('Artist'),
                    trailing: IconButton(
                      onPressed: () {},
                      icon: const Icon(Icons.more_vert),
                    ),
                    onTap: () {},
                  ),
                ),
            ],
          ),
        ),
      ),
    );
    final loaded = tester
        .getSize(
          find
              .descendant(
                of: find.byType(TrackCard).at(1),
                matching: find.byType(Material),
              )
              .first,
        )
        .height;
    expect(loaded, 72);
    for (final skeleton in const <Widget>[
      TrackListSkeleton(itemCount: 3),
      AlbumTrackListSkeleton(itemCount: 3),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: skeleton),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      for (final (rect, _) in _filledRows(tester, skeleton.runtimeType)) {
        expect(rect.height, loaded);
      }
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('a Material tablet loads rows as tall as its loaded ones', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final skeleton in const <Widget>[
      TrackListSkeleton(itemCount: 3),
      AlbumTrackListSkeleton(itemCount: 3),
      ArtistScreenSkeleton(showCoverHeader: false),
    ]) {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(body: skeleton),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      final rows = _filledRows(tester, skeleton.runtimeType);
      // A song row around its 48dp play target or cover; the artist's
      // Popular rows are a phone's, with no rank before the cover.
      final popular = skeleton is ArtistScreenSkeleton;
      for (final (rect, _) in rows) {
        expect(rect.height, popular ? 64 : 72);
      }
      if (popular) {
        final cover = find.descendant(
          of: find.byType(skeleton.runtimeType),
          matching: find.byWidgetPredicate(
            (widget) => widget is SkeletonBox && widget.width == 48,
          ),
        );
        expect(tester.getRect(cover.first).left, 16 + 12);
      }
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final width in [320.0, 1024.0]) {
    for (final brightness in Brightness.values) {
      testWidgets('Material loading rows fit at $width in $brightness', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        for (final skeleton in const [
          TrackListSkeleton(itemCount: 3),
          AlbumTrackListSkeleton(itemCount: 3),
          HomeSearchSkeleton(),
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: brightness == Brightness.light
                  ? AppTheme.light()
                  : AppTheme.dark(),
              home: Scaffold(body: skeleton),
            ),
          );
          await tester.pump(const Duration(milliseconds: 100));
          expect(tester.takeException(), isNull);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    for (final mornye in [false, true]) {
      testWidgets('store skeleton fits at $width with Mornye=$mornye', (
        tester,
      ) async {
        tester.view.physicalSize = Size(width, 1200);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        const paths = MethodChannel('plugins.flutter.io/path_provider');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          paths,
          (_) async => '/tmp/mornye-loading-test',
        );
        addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
        await tester.pumpWidget(
          ProviderScope(
            overrides: [repoProvider.overrideWith(_LoadingRepo.new)],
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.dark)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const RepoTab(),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 100));
        // Material holds the places of its own list.
        expect(
          find.byType(mornye ? ExtensionRow : ShelfListSkeleton),
          findsWidgets,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
