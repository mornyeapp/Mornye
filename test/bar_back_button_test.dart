import 'package:flutter/rendering.dart' show RenderSliver;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/bar_back_button.dart';
import 'package:mornye/widgets/desktop/desktop_commands.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';

import 'support/painted_objects.dart';

const _band = 32.0;

AlbumDetailHeader _album({String title = 'Album'}) => AlbumDetailHeader(
  title: title,
  expandedHeight: 534,
  showTitleInAppBar: false,
  awaitArtwork: false,
  background: const ColoredBox(color: Colors.indigo),
  coverBuilder: (context, size) => const ColoredBox(color: Colors.indigo),
  appBarActions: [HeaderShareMore(onShare: () {}, onMore: (_) {})],
);

/// [header] on a page pushed over a root, so it has somewhere to go back
/// to; [scale] is the Interface size.
Future<void> _pump(
  WidgetTester tester,
  Widget header, {
  ThemeData? theme,
  double scale = 1,
  bool pushed = true,
  ScrollController? controller,
}) async {
  final navigator = GlobalKey<NavigatorState>();
  Widget page(BuildContext context) => Scaffold(
    body: CustomScrollView(
      controller: controller,
      slivers: [
        if (header is AlbumDetailHeader)
          ...header.buildSlivers(context)
        else
          header,
        const SliverToBoxAdapter(child: SizedBox(height: 3000)),
      ],
    ),
  );
  await tester.pumpWidget(
    ProviderScope(
      overrides: [backdropBlurEnabledProvider.overrideWithValue(true)],
      child: MaterialApp(
        navigatorKey: navigator,
        theme: theme ?? AppTheme.dark(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) =>
            AdaptiveUiScaler(userScale: scale, child: child!),
        home: pushed ? const SizedBox() : Builder(builder: page),
      ),
    ),
  );
  if (pushed) {
    navigator.currentState!.push(
      PageRouteBuilder<void>(
        transitionDuration: Duration.zero,
        pageBuilder: (context, _, _) => Builder(builder: page),
      ),
    );
  }
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void _window(WidgetTester tester, Size size, {double band = _band}) {
  tester.view.physicalSize = size * 2.75;
  tester.view.devicePixelRatio = 2.75;
  tester.view.padding = FakeViewPadding(top: band * 2.75);
  addTearDown(tester.view.reset);
}

/// [finder]'s rect in the app's own, scaled, space.
Rect _rect(WidgetTester tester, Finder finder) {
  final inner = tester.renderObject<RenderBox>(find.byType(Scaffold).last);
  final box = tester.renderObject<RenderBox>(finder);
  return box.localToGlobal(Offset.zero, ancestor: inner) & box.size;
}

double _top(WidgetTester tester) =>
    MediaQuery.paddingOf(tester.element(find.byType(Scaffold).last)).top;

Finder _back() => find.descendant(
  of: find.byType(BarBackButton),
  matching: find.byType(AppIconButton),
);

void main() {
  tearDown(() {
    debugDesktopPlatformOverride = null;
    debugAndroidTvOverride = null;
  });

  for (final (device, size, desktop) in [
    ('phone', const Size(392, 872), false),
    ('tablet', const Size(800, 1280), false),
    ('computer', const Size(1280, 800), true),
  ]) {
    testWidgets('a $device\'s page and collection bars hold one back button', (
      tester,
    ) async {
      debugDesktopPlatformOverride = desktop;
      final band = desktop ? 0.0 : _band;
      _window(tester, size, band: band);
      final backs = <Rect>[];
      for (final header in <Widget>[
        const AppSliverHeader.page(title: 'Playback'),
        _album(),
      ]) {
        await _pump(tester, header);
        expect(find.byType(BarBackButton), findsOneWidget);
        final top = _top(tester);
        final back = _rect(tester, _back());
        // At the edge inset, centred on a 56 dp row, a 48 dp target around a
        // 40 dp circle, not the whole slot.
        expect(back.left, 8);
        expect(back.center.dy, top + kToolbarHeight / 2);
        expect(back.size, const Size.square(48));
        final circle = _rect(
          tester,
          find.descendant(of: _back(), matching: find.byType(Material)).first,
        );
        expect(circle.size, const Size.square(40));
        expect(circle.center, back.center);
        backs.add(back);
        await tester.pumpWidget(const SizedBox());
      }
      expect(backs.last, backs.first);
    });
  }

  for (final desktop in [true, false]) {
    testWidgets('a ${desktop ? 'computer' : 'tablet'}\'s back button '
        '${desktop ? 'names' : 'leaves out'} the Back shortcut', (
      tester,
    ) async {
      debugDesktopPlatformOverride = desktop;
      _window(tester, const Size(1280, 800), band: 0);
      final shortcut = desktopShortcutLabel(
        desktopCommandShortcut(DesktopCommand.back)!,
      );
      for (final header in <Widget>[
        const AppSliverHeader.page(title: 'Playback'),
        _album(),
      ]) {
        await _pump(tester, header);
        final tooltip = tester.widget<AppIconButton>(_back()).tooltip;
        expect(tooltip, desktop ? 'Back ($shortcut)' : 'Back');
        await tester.pumpWidget(const SizedBox());
      }
      // A page that does more than leave keeps the plain name.
      await _pump(tester, AppSliverHeader.page(title: 'Edit', onBack: () {}));
      expect(tester.widget<AppIconButton>(_back()).tooltip, 'Back');
    });
  }

  testWidgets('a collection bar\'s actions take its back button\'s circle', (
    tester,
  ) async {
    _window(tester, const Size(392, 872));
    await _pump(tester, _album());
    final share = find.descendant(
      of: find.byType(HeaderShareMore),
      matching: find.byType(AppIconButton),
    );
    expect(share, findsNWidgets(2));
    for (final element in share.evaluate()) {
      expect(AppIconButtonTone.maybeOf(element), isNotNull);
    }
  });

  testWidgets('a scrolled collection bar keeps its buttons painted', (
    tester,
  ) async {
    _window(tester, const Size(392, 872));
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await _pump(tester, _album(), controller: controller);
    controller.jumpTo(40);
    await tester.pump();
    final painted = await paintedObjects(() async {
      controller.jumpTo(60);
      await tester.pump();
    });
    expect(painted.whereType<RenderSliver>(), isNotEmpty);
    final glyphs = find.descendant(
      of: find.byType(AppIconButton),
      matching: find.byType(RichText),
    );
    expect(glyphs, findsNWidgets(3));
    for (final glyph in glyphs.evaluate()) {
      expect(painted, isNot(contains(glyph.renderObject)));
    }
  });

  testWidgets('a computer\'s collection bar starts its word after the button', (
    tester,
  ) async {
    debugDesktopPlatformOverride = true;
    _window(tester, const Size(1280, 800), band: 0);
    final controller = ScrollController();
    addTearDown(controller.dispose);
    await _pump(tester, _album(title: 'Long Album'), controller: controller);
    controller.jumpTo(600);
    await tester.pumpAndSettle();
    final bar = tester.widget<SliverAppBar>(find.byType(SliverAppBar));
    expect(bar.centerTitle, isFalse);
    final back = _rect(tester, _back());
    final word = _rect(
      tester,
      find.descendant(
        of: find.byType(SliverAppBar),
        matching: find.text('Long Album'),
      ),
    );
    // Air between the circle and the word: they never touch.
    expect(word.left, greaterThanOrEqualTo(back.right + 8));
    expect(word.center.dy, closeTo(kToolbarHeight / 2, 1));
  });

  for (final (name, size, scale) in [
    ('phone', const Size(392, 872), 1.0),
    ('360 dp phone at 1.3', const Size(360, 780), 1.3),
  ]) {
    testWidgets('a $name\'s docked collection bar starts its word after the '
        'button and ends it before the actions', (tester) async {
      _window(tester, size);
      final controller = ScrollController();
      addTearDown(controller.dispose);
      const long = 'A Very Long Album Title That Keeps Going On';
      await _pump(
        tester,
        _album(title: long),
        scale: scale,
        controller: controller,
      );
      controller.jumpTo(700);
      await tester.pumpAndSettle();
      final back = _rect(tester, _back());
      final word = _rect(
        tester,
        find.descendant(
          of: find.byType(NavigationToolbar),
          matching: find.text(long),
        ),
      );
      final share = _rect(
        tester,
        find
            .descendant(
              of: find.byType(HeaderShareMore),
              matching: find.byType(AppIconButton),
            )
            .first,
      );
      expect(word.left, greaterThanOrEqualTo(back.right + 8));
      expect(word.right, lessThanOrEqualTo(share.left));
      expect(word.center.dy, closeTo(_top(tester) + kToolbarHeight / 2, 1));
    });
  }

  testWidgets('Mornye and TV keep their back buttons', (tester) async {
    _window(tester, const Size(392, 872));
    for (final header in <Widget>[
      const AppSliverHeader.page(title: 'Playback'),
      _album(),
    ]) {
      await _pump(tester, header, theme: MornyeTheme.build(Brightness.dark));
      expect(find.byType(BarBackButton), findsNothing);
      expect(find.byType(AppIconButtonTone), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
    debugAndroidTvOverride = true;
    _window(tester, const Size(960, 540));
    await _pump(tester, _album());
    expect(find.byType(AppIconButtonTone), findsNothing);
    expect(
      find.descendant(
        of: find.byType(HeaderCircleButton),
        matching: find.byType(AppIconButton),
      ),
      findsNothing,
    );
  });

  testWidgets('Mornye\'s 44 pt glass back takes a 48 dp target', (
    tester,
  ) async {
    _window(tester, const Size(392, 872));
    final handle = tester.ensureSemantics();
    await _pump(
      tester,
      const AppSliverHeader.page(title: 'Playback'),
      theme: MornyeTheme.build(Brightness.dark),
    );
    final disc = tester.getRect(find.byType(AppIconButton));
    expect(disc.size, const Size.square(44));
    final node = tester.getSemantics(find.byType(AppIconButton));
    expect(node.rect.size, const Size.square(48));
    expect(node.getSemanticsData().tooltip, 'Back');
    expect(node.getSemanticsData().flagsCollection.isButton, isTrue);
    // A touch just past the disc's edge still goes back.
    await tester.tapAt(disc.centerLeft - const Offset(1.5, 0));
    await tester.pumpAndSettle();
    expect(find.byType(AppSliverHeader), findsNothing);
    handle.dispose();
  });

  // The Interface size scales the whole app, the bar with it.
  for (final (name, size, scale) in [
    ('a 393 dp phone at 0.8', const Size(393, 852), 0.8),
    ('a 360 dp phone at 1.3', const Size(360, 780), 1.3),
    ('a 1000 x 700 computer at 1.3', const Size(1000, 700), 1.3),
  ]) {
    testWidgets('on $name the back button keeps its place in the row', (
      tester,
    ) async {
      debugDesktopPlatformOverride = name.contains('computer');
      _window(tester, size, band: name.contains('computer') ? 0 : _band);
      await _pump(
        tester,
        const AppSliverHeader.page(title: 'Playback'),
        scale: scale,
      );
      final back = _rect(tester, _back());
      expect(back.left, 8);
      expect(back.center.dy, _top(tester) + kToolbarHeight / 2);
    });
  }
}
