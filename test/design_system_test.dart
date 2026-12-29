import 'dart:io';

import 'package:analyzer/dart/analysis/features.dart';
import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';
import 'package:analyzer/dart/ast/visitor.dart';
import 'package:analyzer/source/line_info.dart';
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/cover_palette.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_selection_pill.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/bar_back_button.dart';
import 'package:mornye/widgets/collection_scaffold.dart';
import 'package:mornye/widgets/motion/mark_title_latch.dart';
import 'package:mornye/widgets/selection_action_button.dart';
import 'package:mornye/widgets/top_bar_frost.dart';
import 'package:mornye/widgets/selection_bottom_bar.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/track_card.dart';

import 'support/app_icon_finder.dart';
import 'support/tooltip_finder.dart';

/// Every Dart source file under `lib/`, used by the source-level contracts
/// below. Those contracts exist because the duplication they guard against was
/// re-introduced by copy-paste several times before the shared widgets landed.
List<File> _libSources() {
  return Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((file) => file.path.endsWith('.dart'))
      .toList();
}

String _basename(File file) => file.uri.pathSegments.last;

class _IconButtonTooltipVisitor extends RecursiveAstVisitor<void> {
  _IconButtonTooltipVisitor({
    required this.file,
    required this.lineInfo,
    required this.offenders,
  });

  final File file;
  final LineInfo lineInfo;
  final List<String> offenders;

  @override
  void visitInstanceCreationExpression(InstanceCreationExpression node) {
    if (const {
      'IconButton',
      'AppIconButton',
    }.contains(node.constructorName.type.name.lexeme)) {
      final hasTooltip = node.argumentList.arguments.any(
        (argument) =>
            argument is NamedArgument && argument.name.lexeme == 'tooltip',
      );
      if (!hasTooltip) {
        final line = lineInfo.getLocation(node.offset).lineNumber;
        offenders.add('${file.path}:$line');
      }
    }
    super.visitInstanceCreationExpression(node);
  }
}

Widget _hostSliver(Widget sliver) {
  return MaterialApp(
    theme: AppTheme.light(),
    home: Scaffold(body: CustomScrollView(slivers: [sliver])),
  );
}

void main() {
  group('AppTokens', () {
    test('is registered on both themes', () {
      expect(AppTheme.light().extension<AppTokens>(), AppTokens.standard);
      expect(AppTheme.dark().extension<AppTokens>(), AppTokens.standard);
      expect(
        AppTheme.dark(isAmoled: true).extension<AppTokens>(),
        AppTokens.standard,
      );
      expect(
        MornyeTheme.build(Brightness.light).extension<AppTokens>(),
        MornyeTheme.tokens,
      );
      expect(
        MornyeTheme.build(Brightness.dark).colorScheme.primary,
        MornyeTheme.accentColor(MornyeAccent.blue, Brightness.dark),
      );
    });

    testWidgets(
      'Mornye keeps a font family and Cupertino tracking in text roles',
      (tester) async {
        final theme = MornyeTheme.build(Brightness.light);
        final apple = theme.platform == TargetPlatform.iOS;
        for (final role in [
          theme.textTheme.bodyLarge,
          theme.textTheme.bodyMedium,
          theme.textTheme.titleMedium,
          theme.textTheme.titleSmall,
          theme.textTheme.labelLarge,
          theme.textTheme.labelSmall,
        ]) {
          expect(role?.fontFamily, apple ? 'CupertinoSystemText' : 'Inter');
          expect(role?.letterSpacing, lessThan(0));
        }
        expect(
          theme.textTheme.headlineLarge?.fontFamily,
          apple ? 'CupertinoSystemDisplay' : 'Inter',
        );
        // SF opens its large sizes up; Inter reads loose without tightening.
        for (final role in [
          theme.textTheme.headlineLarge,
          theme.textTheme.headlineSmall,
          theme.textTheme.titleLarge,
        ]) {
          expect(
            role?.letterSpacing,
            apple ? greaterThan(0) : closeTo(-0.02 * role!.fontSize!, 0.001),
          );
        }
      },
      variant: const TargetPlatformVariant({
        TargetPlatform.iOS,
        TargetPlatform.android,
      }),
    );

    testWidgets('context.tokens falls back to the standard scale', (
      tester,
    ) async {
      AppTokens? seen;
      await tester.pumpWidget(
        MaterialApp(
          // A bare ThemeData registers no extension; widgets must still work.
          theme: ThemeData(),
          home: Builder(
            builder: (context) {
              seen = context.tokens;
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(seen, AppTokens.standard);
    });

    test('lerp interpolates the scale instead of snapping', () {
      const other = AppTokens.standard;
      final doubled = other.copyWith(radiusCard: 40);
      final mid = other.lerp(doubled, 0.5);

      expect(mid.radiusCard, (other.radiusCard + 40) / 2);
    });

    test('badge text stays legible', () {
      // 9-10px badge labels were the accessibility floor violation this token
      // was introduced to fix.
      expect(AppTokens.standard.badgeFontSize, greaterThanOrEqualTo(11));
    });

    test('minimum touch target matches the Material floor', () {
      expect(AppTokens.standard.minTouchTarget, 48);
    });
  });

  group('accessibility contracts', () {
    test('every IconButton has a tooltip-backed accessible name', () {
      final offenders = <String>[];
      for (final file in _libSources()) {
        final result = parseFile(
          path: file.absolute.path,
          featureSet: FeatureSet.latestLanguageVersion(),
        );
        result.unit.accept(
          _IconButtonTooltipVisitor(
            file: file,
            lineInfo: result.lineInfo,
            offenders: offenders,
          ),
        );
      }

      expect(
        offenders,
        isEmpty,
        reason:
            'Icon-only controls must expose a tooltip so TalkBack, VoiceOver, '
            'keyboard users, and pointer users receive the same action name.',
      );
    });

    testWidgets('selection actions expose their label and disabled state', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Center(
                child: SelectionActionButton(
                  icon: Icons.delete,
                  label: 'Delete selected tracks',
                  onPressed: null,
                  colorScheme: AppTheme.light().colorScheme,
                ),
              ),
            ),
          ),
        );

        expect(
          tester.getSemantics(find.byType(SelectionActionButton)),
          matchesSemantics(
            label: 'Delete selected tracks',
            isButton: true,
            hasEnabledState: true,
            isEnabled: false,
          ),
        );
        expect(
          tester.getSize(find.byType(SelectionActionButton)).height,
          greaterThanOrEqualTo(AppTokens.standard.minTouchTarget),
        );
      } finally {
        semantics.dispose();
      }
    });
  });

  group('AppSearchField', () {
    testWidgets('an outside tap clears focus but preserves the query', (
      tester,
    ) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Column(
              children: [
                AppSearchField(
                  controller: controller,
                  hintText: 'Search',
                  clearTooltip: 'Clear',
                  onClear: () {},
                ),
                const Text('Results'),
              ],
            ),
          ),
        ),
      );
      final field = find.byType(EditableText);
      await tester.enterText(field, 'Album');
      await tester.pump();
      final focus = tester.widget<EditableText>(field).focusNode;
      expect(focus.hasFocus, isTrue);
      await tester.tap(find.text('Results'));
      await tester.pump();
      focus.enclosingScope!.requestFocus();
      await tester.pump();
      expect(focus.hasFocus, isFalse);
      expect(tester.testTextInput.isVisible, isFalse);
      expect(controller.text, 'Album');
    });

    testWidgets('a compact Material field keeps its search icon clear of '
        'the round end', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      for (final direction in TextDirection.values) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.dark(),
            home: Directionality(
              textDirection: direction,
              child: Scaffold(
                body: Center(
                  child: SizedBox(
                    width: 220,
                    child: AppSearchField(
                      controller: controller,
                      hintText: 'Find in Library',
                      clearTooltip: 'Clear',
                      onClear: () {},
                      compact: true,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final field = tester.getRect(find.byType(AppSearchField));
        final icon = tester.getRect(findAppIcon(Icons.search));
        final hint = tester.getRect(find.text('Find in Library'));
        expect(field.height, AppSearchField.compactHeight);
        expect(icon.center.dy, field.center.dy);
        if (direction == TextDirection.ltr) {
          expect(icon.left - field.left, AppSearchField.compactIconInset);
          expect(hint.left, greaterThan(icon.right));
        } else {
          expect(field.right - icon.right, AppSearchField.compactIconInset);
          expect(hint.right, lessThan(icon.left));
        }
      }
      expect(tester.takeException(), isNull);
    });

    for (final platform in [TargetPlatform.macOS, TargetPlatform.android]) {
      testWidgets('a compact Material field in a toned toolbar keeps its clear '
          'button plain and inside the focus ring (${platform.name})', (
        tester,
      ) async {
        final controller = TextEditingController(text: 're');
        addTearDown(controller.dispose);
        final theme = AppTheme.dark().copyWith(
          platform: platform,
          materialTapTargetSize: platform == TargetPlatform.macOS
              ? MaterialTapTargetSize.shrinkWrap
              : MaterialTapTargetSize.padded,
        );
        final tone = barControlStyle(theme.colorScheme);
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Center(
                child: IconButtonTheme(
                  data: IconButtonThemeData(style: tone),
                  child: AppIconButtonTone(
                    style: tone,
                    child: SizedBox(
                      width: 220,
                      child: AppSearchField(
                        controller: controller,
                        hintText: 'Find in Library',
                        clearTooltip: 'Clear',
                        onClear: () {},
                        compact: true,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final field = tester.getRect(find.byType(AppSearchField));
        final circle = find.descendant(
          of: find.byType(AppIconButton),
          matching: find.byType(Material),
        );
        final box = tester.getRect(circle.first);
        expect(field.height, AppSearchField.compactHeight);
        expect(box.size, const Size.square(28));
        expect(box.center.dy, field.center.dy);
        expect(
          tester.widget<Material>(circle.first).color ?? Colors.transparent,
          Colors.transparent,
        );
        if (platform == TargetPlatform.macOS) {
          // As far from the end as from the top, so the arcs run parallel.
          expect(field.right - box.right, box.top - field.top);
        } else {
          expect(field.right - box.right, greaterThan(4));
        }
        // The whole height of the field takes the tap on a touch screen.
        await tester.tapAt(
          platform == TargetPlatform.android
              ? Offset(box.center.dx, field.top + 2)
              : box.center,
        );
        await tester.pump();
        expect(controller.text, isEmpty);
      });
    }

    testWidgets('a field beside toolbar buttons is as tall as they are in '
        'Mornye only', (tester) async {
      final controller = TextEditingController();
      addTearDown(controller.dispose);
      Future<double> height({required bool mornye, required bool beside}) {
        return tester
            .pumpWidget(
              ProviderScope(
                child: MaterialApp(
                  theme: mornye
                      ? MornyeTheme.build(Brightness.dark)
                      : AppTheme.dark(),
                  home: Scaffold(
                    body: Align(
                      alignment: Alignment.topCenter,
                      child: AppSearchField(
                        controller: controller,
                        hintText: 'Search',
                        clearTooltip: 'Clear',
                        onClear: () {},
                        besideToolbar: beside,
                      ),
                    ),
                  ),
                ),
              ),
            )
            // A theme change is animated.
            .then((_) => tester.pumpAndSettle())
            .then((_) => tester.getSize(find.byType(AppSearchField)).height);
      }

      final tall = await height(mornye: true, beside: false);
      expect(tall, greaterThan(AppSearchField.toolbarHeight));
      expect(
        await height(mornye: true, beside: true),
        AppSearchField.toolbarHeight,
      );
      // Typed text still fits the lower field.
      await tester.enterText(find.byType(TextField), 'Album');
      await tester.pump();
      expect(tester.takeException(), isNull);
      final material = await height(mornye: false, beside: false);
      expect(await height(mornye: false, beside: true), material);
    });

    for (final direction in TextDirection.values) {
      testWidgets(
        'glass theme selector preserves logical selection in $direction',
        (tester) async {
          var selected = 0;
          await tester.pumpWidget(
            ProviderScope(
              child: MaterialApp(
                theme: MornyeTheme.build(Brightness.light),
                home: Scaffold(
                  body: Directionality(
                    textDirection: direction,
                    child: StatefulBuilder(
                      builder: (context, setState) => MornyeSegmentedControl(
                        labels: const ['System', 'Light', 'Dark'],
                        selectedIndex: selected,
                        onChanged: (index) => setState(() => selected = index),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle(const Duration(milliseconds: 16));
          final systemX = tester.getCenter(find.text('System').first).dx;
          final darkX = tester.getCenter(find.text('Dark').first).dx;
          expect(systemX < darkX, direction == TextDirection.ltr);
          // The package puts a transparent tap layer above the drawn labels.
          await tester.tapAt(tester.getCenter(find.text('Dark').first));
          await tester.pumpAndSettle(const Duration(milliseconds: 16));
          expect(selected, 2);
          await tester.tapAt(tester.getCenter(find.text('System').first));
          await tester.pumpAndSettle(const Duration(milliseconds: 16));
          expect(selected, 0);
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('theme selector skips the glass tab bar with reduced motion', (
      tester,
    ) async {
      var selected = 0;
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: MornyeTheme.build(Brightness.dark),
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Scaffold(
                body: StatefulBuilder(
                  builder: (context, setState) => MornyeSegmentedControl(
                    labels: const ['System', 'Light', 'Dark'],
                    selectedIndex: selected,
                    onChanged: (index) => setState(() => selected = index),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byType(MornyeSelectionPill), findsOneWidget);
      expect(find.text('Dark'), findsOneWidget);
      await tester.tap(find.text('Dark'));
      await tester.pump();
      expect(selected, 2);
      // The pill is at the new selection at once: nothing is left to draw.
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(
        tester.getCenter(find.text('System')).dx <
            tester.getCenter(find.text('Dark')).dx,
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });
    testWidgets('glass search keeps text editing, submit and clear usable', (
      tester,
    ) async {
      final controller = TextEditingController();
      final changes = <String>[];
      String? submitted;
      var cleared = false;
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: MornyeTheme.build(Brightness.dark),
            home: Scaffold(
              body: AppSearchField(
                controller: controller,
                hintText: 'Search library',
                clearTooltip: 'Clear search',
                onChanged: changes.add,
                onSubmitted: (value) => submitted = value,
                onClear: () => cleared = true,
              ),
            ),
          ),
        ),
      );

      expect(find.byType(MornyeGlass), findsOneWidget);
      await tester.tap(find.byType(TextField));
      await tester.enterText(find.byType(TextField), 'Album');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      expect(changes, ['Album']);
      expect(submitted, 'Album');
      await tester.tap(findByTooltip('Clear search'));
      await tester.pump();
      expect(controller.text, isEmpty);
      expect(cleared, isTrue);
      expect(tester.takeException(), isNull);
    });

    testWidgets('uses the shared filled search style and clears input', (
      tester,
    ) async {
      final controller = TextEditingController(text: 'quality');
      var cleared = false;
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: AppSearchField(
              controller: controller,
              hintText: 'Search settings',
              clearTooltip: 'Clear',
              onChanged: (_) {},
              onClear: () => cleared = true,
            ),
          ),
        ),
      );

      final field = tester.widget<TextField>(find.byType(TextField));
      final border = field.decoration!.enabledBorder! as OutlineInputBorder;

      expect(field.decoration!.filled, isTrue);
      expect(border.borderRadius.topLeft.x, AppTokens.standard.radiusSheet);
      expect(findAppIcon(Icons.clear), findsOneWidget);

      await tester.tap(findAppIcon(Icons.clear));
      await tester.pump();

      expect(controller.text, isEmpty);
      expect(cleared, isTrue);
    });
  });

  group('Now Playing actions', () {
    test('uses the app bottom sheet instead of a platform popup menu', () {
      final source = File(
        'lib/screens/now_playing_screen.dart',
      ).readAsStringSync();

      expect(source, contains('showAppBottomSheet<String>'));
      expect(source, isNot(contains('PopupMenuButton')));
    });
  });

  group('CoverPalette', () {
    test(
      'local cache identity changes when artwork is replaced in place',
      () async {
        final directory = Directory.systemTemp.createTempSync(
          'mornye-cover-palette-',
        );
        final file = File('${directory.path}/cover.jpg');
        try {
          file.writeAsBytesSync(const [1, 2, 3]);
          file.setLastModifiedSync(DateTime.utc(2026, 1, 1));
          final before = await CoverPalette.cacheKeyFor(
            file.path,
            Brightness.dark,
          );

          file.writeAsBytesSync(const [4, 5, 6, 7]);
          file.setLastModifiedSync(DateTime.utc(2026, 1, 2));
          final after = await CoverPalette.cacheKeyFor(
            file.path,
            Brightness.dark,
          );

          expect(after, isNot(before));
        } finally {
          directory.deleteSync(recursive: true);
        }
      },
    );
  });

  group('AlbumDetailHeader', () {
    testWidgets('keeps iOS toolbar controls clear of the screen edge', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light().copyWith(platform: TargetPlatform.iOS),
          home: Scaffold(
            body: CustomScrollView(
              slivers: const [
                AlbumDetailHeader(
                  title: 'Album',
                  expandedHeight: 500,
                  showTitleInAppBar: false,
                  background: ColoredBox(color: Colors.orange),
                  appBarActions: [SizedBox.square(dimension: 48)],
                ),
              ],
            ),
          ),
        ),
      );

      final appBar = tester.widget<SliverAppBar>(find.byType(SliverAppBar));
      expect(appBar.leadingWidth, kToolbarHeight + 12);
      expect(appBar.actionsPadding, const EdgeInsetsDirectional.only(end: 12));
      final back = find.descendant(
        of: find.byType(BarBackButton),
        matching: find.byType(AppIconButton),
      );
      expect(tester.getTopLeft(back).dx, 12);
    });
  });

  group('AppSliverHeader', () {
    testWidgets('tab root variant shows the title without a back button', (
      tester,
    ) async {
      await tester.pumpWidget(
        _hostSliver(const AppSliverHeader.tabRoot(title: 'Library')),
      );

      // The large line, and the bar's word it hands over to.
      expect(find.text('Library'), findsAtLeastNWidgets(1));
      expect(findAppIcon(Icons.arrow_back), findsNothing);
    });

    testWidgets('page variant shows a back button that pops the route', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => const Scaffold(
                      body: CustomScrollView(
                        slivers: [AppSliverHeader.page(title: 'Downloads')],
                      ),
                    ),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      // The large line, and the bar's word it hands over to.
      expect(find.text('Downloads'), findsAtLeastNWidgets(1));

      await tester.tap(findAppIcon(Icons.arrow_back));
      await tester.pumpAndSettle();
      expect(find.text('Downloads'), findsNothing);
    });

    testWidgets('a Material phone title is 34/40, bold and tight', (
      tester,
    ) async {
      await tester.pumpWidget(
        _hostSliver(const AppSliverHeader.tabRoot(title: 'Home')),
      );

      // The large line, before the bar's word.
      final style = tester.widget<Text>(find.text('Home').first).style!;
      expect(style.fontSize, 34);
      expect(style.height! * style.fontSize!, closeTo(40, 0.001));
      expect(style.fontWeight, FontWeight.w700);
      expect(style.letterSpacing, -0.8);
    });

    testWidgets('a collapsed Material header paints no band of its own', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: CustomScrollView(
              controller: controller,
              slivers: const [
                AppSliverHeader.page(title: 'Downloads'),
                SliverToBoxAdapter(child: SizedBox(height: 1200)),
              ],
            ),
          ),
        ),
      );
      controller.jumpTo(AppTokens.standard.headerExpandedHeight);
      // The bar's word comes in on the latch.
      await tester.pumpAndSettle();

      final word = find.descendant(
        of: find.byType(MarkTitle),
        matching: find.text('Downloads'),
      );
      final bands = tester.widgetList<ColoredBox>(
        find.ancestor(of: word, matching: find.byType(ColoredBox)),
      );
      // No band paints behind the collapsed title; the page passes under
      // it and the bar's frost treats it.
      expect(bands.where((band) => band.color.a > 0), isEmpty);
      final bar = tester.widget<SliverAppBar>(find.byType(SliverAppBar));
      expect(bar.backgroundColor, Colors.transparent);
      expect(find.byType(TopBarFrost), findsOneWidget);
      expect(
        tester.widget<Text>(word).style?.fontSize,
        AppTokens.standard.headerCollapsedTitleSize,
      );
    });

    // A flip phone's cover screen has no height for a large title.
    for (final page in [false, true]) {
      testWidgets('a short window keeps the title in the toolbar '
          '(${page ? 'page' : 'tab root'})', (tester) async {
        tester.view.physicalSize = const Size(360, 374);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        await tester.pumpWidget(
          _hostSliver(
            page
                ? const AppSliverHeader.page(title: 'Library')
                : const AppSliverHeader.tabRoot(title: 'Library'),
          ),
        );

        expect(tester.getSize(find.byType(FlexibleSpaceBar)).height, 56);
        final style = tester.widget<Text>(find.text('Library')).style!;
        expect(style.fontSize, AppTokens.standard.headerCollapsedTitleSize);
        expect(tester.getRect(find.text('Library')).bottom, lessThan(56));
        expect(tester.takeException(), isNull);
      });
    }

    for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
      testWidgets(
        'collapsed page title clears leading control on ${platform.name}',
        (tester) async {
          final controller = ScrollController();
          addTearDown(controller.dispose);
          final topInset = platform == TargetPlatform.iOS ? 59.0 : 24.0;

          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.light().copyWith(platform: platform),
              home: MediaQuery(
                data: MediaQueryData(
                  size: const Size(430, 932),
                  padding: EdgeInsets.only(top: topInset),
                ),
                child: Scaffold(
                  body: CustomScrollView(
                    controller: controller,
                    slivers: const [
                      AppSliverHeader.page(title: 'Metadata'),
                      SliverToBoxAdapter(child: SizedBox(height: 1200)),
                    ],
                  ),
                ),
              ),
            ),
          );

          controller.jumpTo(AppTokens.standard.headerExpandedHeight);
          await tester.pumpAndSettle();

          // The bar's word, which the large line hands the title to.
          final title = find.descendant(
            of: find.byType(MarkTitle),
            matching: find.text('Metadata'),
          );
          final backIcon = findAppIcon(Icons.arrow_back);
          expect(
            tester.getRect(title).overlaps(tester.getRect(backIcon)),
            isFalse,
          );
          expect(
            tester.widget<Text>(title).style?.fontSize,
            AppTokens.standard.headerCollapsedTitleSize,
          );
        },
      );
    }

    testWidgets('a Mornye tab root sets its title right under the status bar', (
      tester,
    ) async {
      const inset = 30.0;
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await tester.binding.setSurfaceSize(const Size(430, 932));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      Future<Rect> titleRect({required bool mornye, List<Widget>? actions}) {
        return tester
            .pumpWidget(
              MaterialApp(
                theme: mornye
                    ? MornyeTheme.build(Brightness.light)
                    : AppTheme.light(),
                home: MediaQuery(
                  data: const MediaQueryData(
                    size: Size(430, 932),
                    padding: EdgeInsets.only(top: inset),
                  ),
                  child: Scaffold(
                    body: CustomScrollView(
                      controller: controller,
                      slivers: [
                        AppSliverHeader.tabRoot(
                          title: 'Home',
                          actions: actions,
                        ),
                        const SliverToBoxAdapter(child: SizedBox(height: 1200)),
                      ],
                    ),
                  ),
                ),
              ),
            )
            // A theme change is animated.
            .then((_) => tester.pumpAndSettle())
            // The large line; a Material bar's word comes after it.
            .then((_) => tester.getRect(find.text('Home').first));
      }

      final title = await titleRect(mornye: true);
      expect(title.top, greaterThanOrEqualTo(inset));
      expect(title.top, lessThan(inset + 12));

      // Scrolled, it goes up with the page at the size it has.
      final titleWidget = tester.widget<Text>(find.text('Home'));
      controller.jumpTo(10);
      await tester.pump();
      final moved = tester.getRect(find.text('Home'));
      expect(moved.top, moreOrLessEquals(title.top - 10, epsilon: 0.01));
      expect(moved.size, title.size);
      expect(tester.widget<Text>(find.text('Home')), same(titleWidget));
      expect(
        tester.widget<Text>(find.text('Home')).style?.fontSize,
        MornyeTheme.tokens.headerExpandedTitleSize,
      );
      // Then it is gone, and only the status bar's band stays.
      controller.jumpTo(200);
      await tester.pump();
      expect(
        tester.getRect(find.text('Home')).bottom,
        lessThanOrEqualTo(inset),
      );
      expect(find.text('Home').hitTestable(), findsNothing);
      expect(tester.getSize(find.byType(AppBar)).height, inset);
      // The page shows through that band under a fade, with icons that
      // read on the light page.
      final bar = tester.widget<AppBar>(find.byType(AppBar));
      expect(bar.backgroundColor, Colors.transparent);
      expect(bar.systemOverlayStyle?.statusBarIconBrightness, Brightness.dark);
      expect(
        tester.getRect(find.byKey(statusBarFadeKey)),
        const Rect.fromLTWH(0, 0, 430, inset),
      );
      controller.jumpTo(0);

      // Buttons in the toolbar row keep that row above the title.
      final belowButtons = await titleRect(
        mornye: true,
        actions: [IconButton(onPressed: () {}, icon: const Icon(Icons.link))],
      );
      expect(belowButtons.top, greaterThan(inset + kToolbarHeight));
      expect(find.byKey(statusBarFadeKey), findsNothing);

      // Material keeps its tall expressive header.
      final material = await titleRect(mornye: false);
      expect(material.top, greaterThan(inset + kToolbarHeight));
      expect(find.byKey(statusBarFadeKey), findsNothing);
    });

    testWidgets('title trailing button stays on the title line', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      var taps = 0;
      const title = 'Good afternoon, someone with a long name';
      const avatar = Key('avatar');
      await tester.binding.setSurfaceSize(const Size(430, 932));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      await tester.pumpWidget(
        MaterialApp(
          theme: MornyeTheme.build(
            Brightness.light,
          ).copyWith(platform: TargetPlatform.iOS),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(430, 932),
              padding: EdgeInsets.only(top: 59),
            ),
            child: Scaffold(
              body: CustomScrollView(
                controller: controller,
                slivers: [
                  AppSliverHeader.tabRoot(
                    title: title,
                    titleTrailing: IconButton(
                      key: avatar,
                      constraints: const BoxConstraints(
                        minWidth: 56,
                        minHeight: 56,
                      ),
                      onPressed: () => taps++,
                      icon: const SizedBox.square(dimension: 44),
                    ),
                  ),
                  const SliverToBoxAdapter(child: SizedBox(height: 1200)),
                ],
              ),
            ),
          ),
        ),
      );

      void expectOnTitleLine() {
        final text = tester.getRect(find.text(title));
        final button = tester.getRect(find.byKey(avatar));
        expect(button.center.dy, moreOrLessEquals(text.center.dy, epsilon: 1));
        expect(button.right, 430 - 12);
        expect(text.right, lessThanOrEqualTo(button.left));
      }

      expectOnTitleLine();
      await tester.tap(find.byKey(avatar));
      expect(taps, 1);

      // A Mornye tab's line leaves with the page, button and all.
      final atRest = tester.getRect(find.byKey(avatar));
      controller.jumpTo(8);
      await tester.pump();
      expectOnTitleLine();
      expect(tester.getRect(find.byKey(avatar)), atRest.translate(0, -8));
      await tester.tap(find.byKey(avatar));
      expect(taps, 2);

      controller.jumpTo(AppTokens.standard.headerExpandedHeight);
      await tester.pump();
      expect(find.byKey(avatar).hitTestable(), findsNothing);
    });

    testWidgets(
      'collapsing header picture-scales during intermediate scroll frames',
      (tester) async {
        // A TV keeps the collapsing header; refreshed Material hands its
        // title over instead.
        debugAndroidTvOverride = true;
        addTearDown(() => debugAndroidTvOverride = null);
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: CustomScrollView(
                controller: controller,
                slivers: const [
                  AppSliverHeader.tabRoot(title: 'Library'),
                  SliverToBoxAdapter(child: SizedBox(height: 1200)),
                ],
              ),
            ),
          ),
        );

        // At rest (fully expanded), text renders natively without Transform.
        expect(
          find.ancestor(
            of: find.text('Library'),
            matching: find.byWidgetPredicate(
              (w) => w is Transform && w.filterQuality == FilterQuality.low,
            ),
          ),
          findsNothing,
        );

        // Mid-collapse, title scales as a picture from the expanded font size.
        controller.jumpTo(32);
        await tester.pump();
        expect(
          find.ancestor(
            of: find.text('Library'),
            matching: find.byWidgetPredicate(
              (w) => w is Transform && w.filterQuality == FilterQuality.low,
            ),
          ),
          findsOneWidget,
        );
        // The Material phone's expanded title size.
        expect(tester.widget<Text>(find.text('Library')).style?.fontSize, 34);

        // Fully collapsed returns to crisp native collapsed font size.
        controller.jumpTo(AppTokens.standard.headerExpandedHeight);
        await tester.pump();
        expect(
          find.ancestor(
            of: find.text('Library'),
            matching: find.byWidgetPredicate(
              (w) => w is Transform && w.filterQuality == FilterQuality.low,
            ),
          ),
          findsNothing,
        );
        expect(
          tester.widget<Text>(find.text('Library')).style?.fontSize,
          AppTokens.standard.headerCollapsedTitleSize,
        );
      },
    );

    test('is the only collapsing header implementation left', () {
      final offenders = _libSources()
          .where(
            (file) =>
                file.readAsStringSync().contains('expandedTitleScale') &&
                _basename(file) != 'app_sliver_header.dart',
          )
          .map(_basename)
          .toList();

      expect(
        offenders,
        isEmpty,
        reason:
            'Collapsing headers must go through AppSliverHeader so the type '
            'ramp cannot fork again.',
      );
    });
  });

  group('AppBottomSheet', () {
    testWidgets('supplies one handle plus the title block', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showAppBottomSheet<void>(
                  context: context,
                  title: 'Open on',
                  subtitle: 'Track - Artist',
                  builder: (_) => const Text('body'),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      expect(find.byType(AppSheetHandle), findsOneWidget);
      expect(find.text('Open on'), findsOneWidget);
      expect(find.text('Track - Artist'), findsOneWidget);
      expect(find.text('body'), findsOneWidget);
    });

    testWidgets('sheet shape comes from the token scale', (tester) async {
      final shape =
          AppTheme.light().bottomSheetTheme.shape! as RoundedRectangleBorder;
      final radius = shape.borderRadius.resolve(TextDirection.ltr).topLeft.x;

      expect(radius, AppTokens.standard.radiusSheet);
    });

    test('no screen hand-rolls a drag handle any more', () {
      final handlePattern = RegExp(
        r'height:\s*4,[\s\S]{0,200}?BorderRadius\.circular\(2\)',
      );
      final offenders = _libSources()
          .where(
            (file) =>
                handlePattern.hasMatch(file.readAsStringSync()) &&
                _basename(file) != 'app_bottom_sheet.dart',
          )
          .map(_basename)
          .toList();

      expect(
        offenders,
        isEmpty,
        reason: 'Use AppSheetHandle instead of rebuilding the pill.',
      );
    });

    test('no call site overrides the modal sheet shape', () {
      final shapeOverride = RegExp(
        r'shape:\s*(?:const\s+)?RoundedRectangleBorder\(\s*borderRadius:\s*'
        r'(?:const\s+)?BorderRadius\.vertical\(',
      );
      final offenders = _libSources()
          .where((file) {
            final source = file.readAsStringSync();
            // The ends of a list may have such corners, a sheet may not.
            return source.contains('BottomSheet') &&
                shapeOverride.hasMatch(source) &&
                _basename(file) != 'app_theme.dart';
          })
          .map(_basename)
          .toList();

      expect(
        offenders,
        isEmpty,
        reason:
            'Sheet radius belongs to bottomSheetTheme, which reads '
            'AppTokens.radiusSheet.',
      );
    });
  });

  group('TrackCard', () {
    Widget host(Widget child) => MaterialApp(
      theme: AppTheme.light(),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: Scaffold(body: child),
    );

    for (final mornye in [false, true]) {
      testWidgets('skipped Library songs keep the row height and text width '
          '(Mornye: $mornye)', (tester) async {
        final theme = mornye
            ? MornyeTheme.build(Brightness.light)
            : AppTheme.light();
        final tokens = theme.extension<AppTokens>() ?? AppTokens.standard;
        const subtitle = SizedBox(width: double.infinity, height: 64);
        final card = TrackCard(
          leading: SizedBox.square(dimension: tokens.coverList),
          title: 'Song',
          subtitle: subtitle,
          trailing: SizedBox.square(dimension: tokens.minTouchTarget),
        );
        final skipped = TrackCard.measureLibraryRow(
          title: card.title,
          subtitle: subtitle,
        );
        await tester.pumpWidget(
          host(
            Theme(
              data: theme,
              child: SizedBox(
                width: 360,
                child: Column(
                  children: [
                    for (final row in [card, skipped])
                      TrackCardSegment.at(index: 0, count: 3, child: row),
                  ],
                ),
              ),
            ),
          ),
        );
        final rows = find.byType(TrackCardSegment);
        final labels = find.byWidget(subtitle);
        expect(tester.getSize(rows.last), tester.getSize(rows.first));
        expect(tester.getSize(labels.last), tester.getSize(labels.first));
      });
    }

    testWidgets('lays out leading, title, subtitle and trailing', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          const TrackCard(
            leading: Icon(Icons.music_note),
            title: 'Song',
            subtitle: Text('Artist'),
            trailing: Icon(Icons.play_arrow),
          ),
        ),
      );

      expect(find.text('Song'), findsOneWidget);
      expect(find.text('Artist'), findsOneWidget);
      expect(findAppIcon(Icons.play_arrow), findsOneWidget);
    });

    testWidgets('selection mode swaps the trailing action for a tick', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(
          const TrackCard(
            leading: Icon(Icons.music_note),
            title: 'Song',
            trailing: Icon(Icons.play_arrow),
            isSelectionMode: true,
            isSelected: true,
          ),
        ),
      );

      expect(findAppIcon(Icons.play_arrow), findsNothing);
      expect(findAppIcon(Icons.check), findsOneWidget);
    });

    testWidgets('a filled row takes the fill of the other connected lists', (
      tester,
    ) async {
      await tester.pumpWidget(
        host(const TrackCard(leading: SizedBox.shrink(), title: 'Song')),
      );

      final context = tester.element(find.text('Song'));
      final card = tester.widget<AppContentCard>(find.byType(AppContentCard));
      expect(card.color, settingsGroupColor(context));
      expect(card.color, isNot(Theme.of(context).colorScheme.surface));
    });

    testWidgets('flat style keeps the row transparent', (tester) async {
      await tester.pumpWidget(
        host(
          const TrackCard(
            leading: SizedBox.shrink(),
            title: 'Song',
            style: TrackCardStyle.flat,
          ),
        ),
      );

      // Transparent, in the current-row fill's hue so that fill fades in.
      final card = tester.widget<AppContentCard>(find.byType(AppContentCard));
      expect(card.color?.a, 0);
      expect(
        card.color?.withValues(alpha: 1),
        Theme.of(
          tester.element(find.text('Song')),
        ).colorScheme.primaryContainer,
      );
    });

    testWidgets('flat style keeps trailing actions near the card edge', (
      tester,
    ) async {
      const trailingKey = Key('flat-trailing');
      await tester.pumpWidget(
        host(
          const SizedBox(
            width: 320,
            child: TrackCard(
              leading: SizedBox(width: 24),
              title: 'Song',
              style: TrackCardStyle.flat,
              trailing: SizedBox(key: trailingKey, width: 48, height: 48),
            ),
          ),
        ),
      );

      final cardRect = tester.getRect(find.byType(AppContentCard));
      final trailingRect = tester.getRect(find.byKey(trailingKey));
      // A 4dp margin and 12dp of padding end the content on the 16dp page
      // margin, with the highlight 12dp beyond it.
      expect(cardRect.right - trailingRect.right, 16);
    });

    for (final scale in [1.0, 1.3]) {
      testWidgets('a skipped dense Library box keeps the laid-out row height '
          '(text scale $scale)', (tester) async {
        final subtitle = Text(
          'Artist · 24-bit',
          maxLines: 1,
          style: AppTheme.light().textTheme.bodyMedium,
        );
        // A row inside a run, as the Library lays its songs out.
        final card = TrackCardSegment(
          first: false,
          last: false,
          child: TrackCard(
            dense: true,
            leading: const SizedBox.square(dimension: materialRowCoverSize),
            title: 'Song',
            subtitle: subtitle,
            trailing: const SizedBox.square(dimension: 48),
          ),
        );
        final skipped = TrackCardSegment(
          first: false,
          last: false,
          child: TrackCard.measureLibraryRow(
            title: 'Song',
            subtitle: subtitle,
            dense: true,
            leadingSize: materialRowCoverSize,
          ),
        );
        await tester.pumpWidget(
          host(
            MediaQuery(
              data: MediaQueryData(textScaler: TextScaler.linear(scale)),
              child: SizedBox(
                width: 390,
                child: Column(
                  children: [
                    KeyedSubtree(key: const Key('laid-out'), child: card),
                    KeyedSubtree(key: const Key('measured'), child: skipped),
                  ],
                ),
              ),
            ),
          ),
        );
        final laidOut = tester.getSize(find.byKey(const Key('laid-out')));
        expect(
          tester.getSize(find.byKey(const Key('measured'))).height,
          laidOut.height,
        );
        if (scale == 1.0) {
          // 52dp cover, 8dp above and below, 1dp margins: 70dp apart.
          expect(laidOut.height, 70);
        }
      });
    }

    testWidgets('grid variant is a real button with a semantic label', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        host(
          SizedBox(
            width: 160,
            child: TrackGridCard(
              cover: const ColoredBox(color: Colors.grey),
              title: 'Song',
              subtitle: const Text('Artist'),
              semanticLabel: 'Song by Artist',
              onTap: () => taps++,
            ),
          ),
        ),
      );

      // A bare GestureDetector gave no ripple and no semantics; the shared
      // card uses InkWell + Semantics instead.
      expect(find.byType(InkWell), findsOneWidget);
      await tester.tap(find.byType(InkWell));
      expect(taps, 1);
    });

    for (final mornye in [false, true]) {
      testWidgets('grid variant names its song in the main text colour '
          '(mornye=$mornye)', (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.light)
                : AppTheme.light(),
            home: const Scaffold(
              body: SizedBox(
                width: 160,
                child: TrackGridCard(
                  cover: ColoredBox(color: Colors.grey),
                  title: 'Song',
                  subtitle: Text('Artist'),
                ),
              ),
            ),
          ),
        );

        final name = find.text('Song');
        final text = tester.widget<Text>(name);
        final scheme = Theme.of(tester.element(name)).colorScheme;
        expect(text.style?.color, scheme.onSurface);
      });
    }

    testWidgets('grid play action keeps a compact visual and 48dp hit box', (
      tester,
    ) async {
      var taps = 0;
      await tester.pumpWidget(
        host(
          Align(
            child: TrackGridPlayButton(
              tooltip: 'Play Song by Artist',
              onPressed: () => taps++,
            ),
          ),
        ),
      );

      final action = find.byType(TrackGridPlayButton);
      final button = find.descendant(
        of: action,
        matching: find.byType(IconButton),
      );
      final visual = find.descendant(
        of: action,
        matching: find.byType(Container),
      );

      expect(tester.getSize(button), const Size.square(48));
      expect(
        tester.getSize(visual),
        const Size.square(TrackGridPlayButton.visualDiameter),
      );
      expect(tester.getBottomRight(visual), tester.getBottomRight(button));

      await tester.tap(button);
      expect(taps, 1);
    });

    for (final (mornye, compact, direction) in [
      (false, false, TextDirection.ltr),
      (false, false, TextDirection.rtl),
      (false, true, TextDirection.ltr),
      (true, false, TextDirection.ltr),
    ]) {
      testWidgets('grid play action keeps hover and press on its circle '
          '(Mornye: $mornye, compact: $compact, ${direction.name})', (
        tester,
      ) async {
        final boundary = GlobalKey();
        var taps = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: mornye
                ? MornyeTheme.build(Brightness.dark)
                : AppTheme.dark(),
            home: Directionality(
              textDirection: direction,
              child: Center(
                child: RepaintBoundary(
                  key: boundary,
                  child: Material(
                    color: Colors.black,
                    child: TrackGridPlayButton(
                      tooltip: 'Play Song by Artist',
                      onPressed: () => taps++,
                      compact: compact,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final button = find.byType(TrackGridPlayButton);
        final size = tester.getSize(button);
        final radius =
            (compact
                ? TrackGridPlayButton.compactDiameter
                : TrackGridPlayButton.visualDiameter) /
            2;
        final center = Offset(
          direction == TextDirection.ltr ? size.width - radius : radius,
          size.height - radius,
        );

        // The colour near the circle's top edge, clear of the glyph; no pixel
        // outside the circle may be painted.
        Future<Color> circleColor(String state) async {
          final render =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final bytes = (await tester.runAsync(() async {
            final image = await render.toImage();
            final data = await image.toByteData();
            image.dispose();
            return data;
          }))!;
          final width = size.width.round();
          Color at(int x, int y) {
            final i = (y * width + x) * 4;
            return Color.fromARGB(
              bytes.getUint8(i + 3),
              bytes.getUint8(i),
              bytes.getUint8(i + 1),
              bytes.getUint8(i + 2),
            );
          }

          final stray = [
            for (var y = 0; y < size.height.round(); y++)
              for (var x = 0; x < width; x++)
                if ((Offset(x + 0.5, y + 0.5) - center).distance > radius + 1 &&
                    at(x, y) != const Color(0xFF000000))
                  (x, y),
          ];
          expect(stray, isEmpty, reason: '$state paints beside the circle');
          return at(center.dx.round(), (center.dy - radius + 4).round());
        }

        final rest = await circleColor('rest');
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        await mouse.addPointer(location: Offset.zero);
        await mouse.moveTo(tester.getCenter(button));
        await tester.pumpAndSettle();
        final hover = await circleColor('hover');
        await mouse.down(tester.getCenter(button));
        await tester.pump(const Duration(milliseconds: 200));
        final press = await circleColor('press');
        await mouse.up();
        await tester.pumpAndSettle();

        // Mornye has no hover fill; both styles show the press.
        expect(hover, mornye ? rest : isNot(rest));
        expect(press, isNot(rest));

        // The hit box reaches past the circle.
        expect(taps, 1);
        await tester.tapAt(
          tester.getRect(button).topCenter + const Offset(0, 2),
        );
        expect(taps, 2);
      });
    }
  });

  group('selection bar', () {
    test(
      'selection bars and menu popups use their dedicated overlay hosts',
      () {
        // Menus, covers in flight, the mini player's drag preview and the
        // like own their overlay lifecycle; they are not selection bars.
        const overlayHosts = {
          'selection_bottom_bar.dart',
          'app_menu_button.dart',
          'context_menu.dart',
          'desk_pair_request.dart',
          'look_dock.dart',
          'mini_player.dart',
          'mini_player_handoff.dart',
          'lifted_cover.dart',
          'row_player.dart',
          'onboarding_opening.dart',
          'sleep_timer_pill.dart',
          'update_sheet.dart',
        };
        final offenders = _libSources()
            .where(
              (file) =>
                  file.readAsStringSync().contains('OverlayEntry(') &&
                  !overlayHosts.contains(_basename(file)),
            )
            .map(_basename)
            .toList();

        expect(
          offenders,
          isEmpty,
          reason:
              'Selection bars must mount through SelectionOverlayController so '
              'they animate identically and clear the shell navigation bar.',
        );
      },
    );

    testWidgets('shell host keeps modal routes above the selection bar', (
      tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(430, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final controller = SelectionOverlayController();
      addTearDown(controller.dispose);
      BuildContext? pageContext;
      var selectionTaps = 0;
      var sheetTaps = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: SelectionOverlayHost(
            child: Builder(
              builder: (context) {
                pageContext = context;
                return const Scaffold(body: SizedBox.expand());
              },
            ),
          ),
        ),
      );

      controller.show(
        pageContext!,
        (_) => GestureDetector(
          key: const ValueKey('selection-hit-target'),
          behavior: HitTestBehavior.opaque,
          onTap: () => selectionTaps++,
          child: const SizedBox(height: 200),
        ),
      );
      await tester.pumpAndSettle();

      final sheetClosed = showModalBottomSheet<void>(
        context: pageContext!,
        useRootNavigator: true,
        enableDrag: false,
        builder: (_) => GestureDetector(
          key: const ValueKey('sheet-hit-target'),
          behavior: HitTestBehavior.opaque,
          onTap: () => sheetTaps++,
          child: const SizedBox(height: 300),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('sheet-hit-target')), findsOneWidget);
      expect(find.byKey(const ValueKey('selection-hit-target')), findsNothing);
      expect(selectionTaps, 0);
      expect(sheetTaps, 0);

      Navigator.of(pageContext!, rootNavigator: true).pop();
      await tester.pumpAndSettle();
      await sheetClosed;

      expect(
        find.byKey(const ValueKey('selection-hit-target')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('selection-hit-target')));
      await tester.pump();
      expect(selectionTaps, 1);
    });
  });

  testWidgets('the Mornye phone selection bar ends level with the tab bar', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // The tab bar underneath keeps the system inset, or 8 without one.
    for (final (inset, margin) in [(0.0, 8.0), (24.0, 24.0)]) {
      tester.view.viewPadding = FakeViewPadding(bottom: inset);
      tester.view.padding = FakeViewPadding(bottom: inset);
      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: MornyeTheme.build(Brightness.dark),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: SelectionBottomBar(
                  selectedCount: 1,
                  allSelected: false,
                  onClose: () {},
                  onToggleSelectAll: () {},
                  bottomPadding: 0,
                  children: const [
                    SizedBox(key: ValueKey('last-action'), height: 40),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final panel = tester.getRect(find.byType(MornyeGlassPanel));
      expect(panel.bottom, 800 - margin, reason: 'system inset $inset');
      // The last action keeps the 16 of the sides from the lower edge.
      final action = tester.getRect(find.byKey(const ValueKey('last-action')));
      expect(panel.bottom - action.bottom, 16);
    }
  });

  group('CollectionScaffold', () {
    testWidgets('mounts the selection bar only while selecting', (
      tester,
    ) async {
      Widget host({required bool selecting}) => MaterialApp(
        theme: AppTheme.light(),
        home: CollectionScaffold(
          scrollController: ScrollController(),
          isSelectionMode: selecting,
          onExitSelectionMode: () {},
          bottomInset: 0,
          appBar: const SliverToBoxAdapter(child: SizedBox(height: 10)),
          slivers: const [SliverToBoxAdapter(child: Text('content'))],
          selectionBarBuilder: (_) => const Text('selection-bar'),
        ),
      );

      await tester.pumpWidget(host(selecting: false));
      await tester.pumpAndSettle();
      expect(find.text('selection-bar'), findsNothing);

      await tester.pumpWidget(host(selecting: true));
      await tester.pumpAndSettle();
      expect(find.text('selection-bar'), findsOneWidget);

      await tester.pumpWidget(host(selecting: false));
      await tester.pumpAndSettle();
      expect(find.text('selection-bar'), findsNothing);
    });

    testWidgets('reserves the measured height of a multi-row selection bar', (
      tester,
    ) async {
      var barBuilds = 0;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: CollectionScaffold(
            scrollController: ScrollController(),
            isSelectionMode: true,
            onExitSelectionMode: () {},
            bottomInset: 0,
            appBar: const SliverToBoxAdapter(child: SizedBox(height: 10)),
            slivers: const [SliverToBoxAdapter(child: Text('content'))],
            selectionBarBuilder: (_) {
              barBuilds++;
              return const SizedBox(height: 260);
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(barBuilds, 1);
      expect(
        tester
            .getSize(find.byKey(const ValueKey('collection-selection-spacer')))
            .height,
        260,
      );
    });

    test('every collection screen goes through the shared shell', () {
      const screens = [
        'album_screen.dart',
        'playlist_screen.dart',
        'local_album_screen.dart',
        'downloaded_album_screen.dart',
        'library_tracks_folder_screen.dart',
      ];
      final offenders = <String>[];
      for (final name in screens) {
        final file = _libSources().firstWhere(
          (candidate) => _basename(candidate) == name,
        );
        if (!file.readAsStringSync().contains('CollectionScaffold(')) {
          offenders.add(name);
        }
      }

      expect(
        offenders,
        isEmpty,
        reason:
            'Collection screens must share CollectionScaffold; hand-rolled '
            'Scaffold + PopScope + selection plumbing is what let the four '
            'album-style screens drift apart.',
      );
    });

    test('the playlist screen supports multi-select', () {
      final playlist = _libSources().firstWhere(
        (file) => _basename(file) == 'playlist_screen.dart',
      );
      final source = playlist.readAsStringSync();

      expect(source, contains('SelectionModeMixin<PlaylistScreen>'));
      expect(source, contains('selectionBarBuilder:'));
      expect(source, contains('isSelectionMode: isSelectionMode'));
    });
  });

  group('settings components', () {
    testWidgets('choice chip meets the minimum touch target', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Row(
              children: [
                SettingsChoiceChip(
                  label: 'Stable',
                  isSelected: true,
                  onTap: () {},
                  expand: true,
                ),
              ],
            ),
          ),
        ),
      );

      final size = tester.getSize(find.byType(SettingsChoiceChip));
      expect(
        size.height,
        greaterThanOrEqualTo(AppTokens.standard.minTouchTarget),
      );
    });

    testWidgets('info card renders title, message and action', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: SettingsInfoCard(
              icon: Icons.warning_amber_outlined,
              tone: SettingsInfoTone.error,
              title: 'Folder lost',
              message: 'Pick it again',
              action: TextButton(onPressed: () {}, child: const Text('Fix')),
            ),
          ),
        ),
      );

      expect(find.text('Folder lost'), findsOneWidget);
      expect(find.text('Pick it again'), findsOneWidget);
      expect(find.text('Fix'), findsOneWidget);
    });
  });
}
