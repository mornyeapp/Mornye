import 'dart:async';
import 'dart:ui' show Tristate;

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart'
    show
        FontLoader,
        MethodCall,
        StandardMethodCodec,
        SystemChannels,
        rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/theme_settings.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/places/place_parts.dart';
import 'package:mornye/screens/settings/settings_tab.dart';
import 'package:mornye/services/app_remote_config_service.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/mornye_page_sheet.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/tooltip_finder.dart';

const _size = Size(390, 844);
const _statusBar = 47.0;

Future<void> _openSheet(
  WidgetTester tester, {
  Brightness brightness = Brightness.dark,
  double textScale = 1,
  Size size = _size,
  double scale = 1,
}) async {
  SharedPreferences.setMockInitialValues({});
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.view.padding = const FakeViewPadding(top: _statusBar, bottom: 34);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final container = ProviderContainer(
    overrides: [
      initialSettingsProvider.overrideWithValue(const AppSettings()),
      settingsLinkInUseProvider.overrideWithValue(false),
    ],
  );
  addTearDown(container.dispose);
  final remoteConfig = AppRemoteConfigService(
    client: MockClient((_) async => http.Response('{}', 200)),
  );
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: MornyeTheme.build(brightness, accent: MornyeAccent.blue),
        locale: const Locale('en'),
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) =>
            AdaptiveUiScaler(userScale: scale, child: child!),
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => showSettingsSheet(
                  context,
                  remoteConfigService: remoteConfig,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
}

Finder get _sheetHeader => find.byType(MornyePageSheetHeader);

void main() {
  testWidgets('the sheet rises below the status bar with a leading title '
      'and a round Close button', (tester) async {
    await _openSheet(tester);

    expect(_sheetHeader, findsOneWidget);
    final close = findByTooltip('Close');
    expect(close, findsOneWidget);
    expect(tester.getSize(close).width, lessThanOrEqualTo(44));
    // A strip of the page behind stays visible under the status bar.
    final sheet = find.byType(ClipRSuperellipse).first;
    expect(tester.getTopLeft(sheet).dy, greaterThan(_statusBar));
    expect(tester.getTopLeft(sheet).dy, lessThan(_statusBar + 24));
    final title = find.descendant(
      of: _sheetHeader,
      matching: find.text('Settings'),
    );
    expect(tester.getTopLeft(title).dx, lessThan(32));
    // The tab bar would sit at the bottom; the sheet reaches the edge.
    expect(tester.getBottomLeft(sheet).dy, _size.height);
    expect(tester.takeException(), isNull);
  });

  testWidgets('plain groups round the ink at the first and last row', (
    tester,
  ) async {
    await _openSheet(tester);
    final group = find.ancestor(
      of: find.text('Appearance'),
      matching: find.byType(SettingsGroup),
    );
    expect(
      find.descendant(of: group, matching: find.byType(SettingsSearchTarget)),
      findsNothing,
    );
    final rows = tester.widgetList<InkWell>(
      find.descendant(of: group, matching: find.byType(InkWell)),
    );
    const corner = Radius.circular(28);
    expect(rows.length, greaterThan(1));
    expect(rows.first.borderRadius, const BorderRadius.vertical(top: corner));
    expect(rows.last.borderRadius, const BorderRadius.vertical(bottom: corner));

    Finder cardIn(Finder parent) => find
        .descendant(
          of: parent,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Container && widget.decoration is BoxDecoration,
          ),
        )
        .first;
    expect(tester.widget<Container>(cardIn(group)).clipBehavior, Clip.none);
    // The profile tile has custom content and keeps the complete clip.
    final profile = find.byType(SettingsGroup).first;
    expect(
      tester.widget<Container>(cardIn(profile)).clipBehavior,
      Clip.antiAlias,
    );
  });

  testWidgets('a row opens its page inside the sheet with Back and a '
      'centered title; Back returns to the list', (tester) async {
    await _openSheet(tester);
    final sheetTop = tester.getTopLeft(find.byType(ClipRSuperellipse).first);

    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();

    expect(_sheetHeader, findsOneWidget);
    expect(findByTooltip('Back'), findsOneWidget);
    expect(findByTooltip('Close'), findsNothing);
    final title = find.descendant(
      of: _sheetHeader,
      matching: find.text('Appearance'),
    );
    expect(tester.getCenter(title).dx, moreOrLessEquals(_size.width / 2));
    // The sheet stays where it was while its page changes.
    expect(tester.getTopLeft(find.byType(ClipRSuperellipse).first), sheetTop);

    await tester.tap(findByTooltip('Back'));
    await tester.pumpAndSettle();
    expect(findByTooltip('Close'), findsOneWidget);
    expect(findByTooltip('Back'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('system back pops the inner page first, then the sheet', (
    tester,
  ) async {
    await _openSheet(tester);
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(findByTooltip('Close'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_sheetHeader, findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('Close dismisses the sheet', (tester) async {
    await _openSheet(tester);
    await tester.tap(findByTooltip('Close'));
    await tester.pumpAndSettle();
    expect(_sheetHeader, findsNothing);
    expect(find.byType(SettingsTab), findsNothing);
  });

  testWidgets('the dismiss barrier stays built while the sheet slides away', (
    tester,
  ) async {
    await _openSheet(tester);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is Semantics &&
            widget.properties.label == 'Dismiss' &&
            widget.properties.onDismiss != null,
      ),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(160, _statusBar / 2));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));

    final sheet = find.byType(ClipRSuperellipse).first;
    final start = tester.getTopLeft(sheet).dy;
    var rebuilds = 0;
    final previous = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previous?.call(element, builtOnce);
      if (element.widget is ModalBarrier) rebuilds++;
    };
    try {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    } finally {
      debugOnRebuildDirtyWidget = previous;
    }
    expect(tester.getTopLeft(sheet).dy, greaterThan(start));
    expect(rebuilds, 0);
    await tester.pumpAndSettle();
    expect(_sheetHeader, findsNothing);
    expect(find.text('Open'), findsOneWidget);
  });

  testWidgets('a drag down at the top of the list dismisses the sheet, a '
      'short one does not', (tester) async {
    await _openSheet(tester);
    final list = find.byType(CustomScrollView).first;

    await tester.drag(list, const Offset(0, 60));
    await tester.pumpAndSettle();
    expect(_sheetHeader, findsOneWidget);

    await tester.fling(list, const Offset(0, 300), 1500);
    await tester.pumpAndSettle();
    expect(_sheetHeader, findsNothing);
  });

  testWidgets('a drag down on an inner page does not dismiss the sheet', (
    tester,
  ) async {
    await _openSheet(tester);
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();

    await tester.fling(
      find.byType(CustomScrollView).last,
      const Offset(0, 300),
      1500,
    );
    await tester.pumpAndSettle();
    expect(findByTooltip('Back'), findsOneWidget);
  });

  for (final brightness in Brightness.values) {
    testWidgets('groups stay one step lighter than the sheet '
        '(${brightness.name})', (tester) async {
      await _openSheet(tester, brightness: brightness);
      final group = tester.element(find.byType(SettingsGroup).first);
      final sheet = mornyePageSheetColor(group);
      expect(Theme.of(group).scaffoldBackgroundColor, sheet);
      expect(settingsGroupColor(group), isNot(sheet));
      if (brightness == Brightness.dark) {
        // Lighter than the black page, so the sheet reads as a layer.
        expect(sheet, isNot(Colors.black));
        expect(
          settingsGroupColor(group).computeLuminance(),
          greaterThan(sheet.computeLuminance()),
        );
      }
    });
  }

  testWidgets('large text keeps both headers within the sheet', (tester) async {
    await _openSheet(tester, textScale: 2);
    expect(tester.takeException(), isNull);
    final close = findByTooltip('Close');
    final title = find.descendant(
      of: _sheetHeader,
      matching: find.text('Settings'),
    );
    expect(
      tester.getTopRight(title).dx,
      lessThanOrEqualTo(tester.getTopLeft(close).dx),
    );

    await tester.scrollUntilVisible(
      find.text('Appearance'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Appearance'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(findByTooltip('Back'), findsOneWidget);
  });

  testWidgets('predictive back lowers the root sheet under the finger, '
      'returns on cancel, and dismisses on commit', (tester) async {
    Future<void> sendBack(String method, [double? progress]) async {
      final args = progress == null
          ? null
          : <String, Object?>{
              'touchOffset': <double>[0, 400],
              'progress': progress,
              'swipeEdge': 0,
            };
      await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
        SystemChannels.backGesture.name,
        const StandardMethodCodec().encodeMethodCall(MethodCall(method, args)),
        (_) {},
      );
    }

    await _openSheet(tester);
    final sheet = find.byType(ClipRSuperellipse).first;
    final restingTop = tester.getTopLeft(sheet).dy;

    void checkTint() {
      final barrier = find.byWidgetPredicate(
        (widget) =>
            widget is ModalBarrier && widget.semanticsLabel == 'Dismiss',
      );
      final tint = find
          .ancestor(of: barrier, matching: find.byType(CustomPaint))
          .first;
      final corners = tester.widget<ClipRSuperellipse>(sheet).borderRadius;
      final radius = corners.resolve(TextDirection.ltr).topLeft.y;
      final bottom = tester.getTopLeft(sheet).dy + radius;
      expect(tester.getSize(barrier), _size);
      expect(
        tester.renderObject(tint),
        paints..rect(rect: Rect.fromLTWH(0, 0, _size.width, bottom)),
      );
    }

    checkTint();
    await sendBack('startBackGesture', 0);
    await sendBack('updateBackGestureProgress', 0.6);
    await tester.pump();
    expect(tester.getTopLeft(sheet).dy, greaterThan(restingTop + 40));
    checkTint();

    await sendBack('cancelBackGesture');
    await tester.pumpAndSettle();
    expect(_sheetHeader, findsOneWidget);
    expect(
      tester.getTopLeft(sheet).dy,
      moreOrLessEquals(restingTop, epsilon: 1),
    );
    checkTint();

    await sendBack('startBackGesture', 0);
    await sendBack('updateBackGestureProgress', 0.5);
    await tester.pump();
    await sendBack('commitBackGesture');
    await tester.pumpAndSettle();
    expect(_sheetHeader, findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('on a tablet', () {
    const tablet = Size(1194, 834);
    final list = find.byKey(const ValueKey('settings-category-list'));
    Finder row(String title) =>
        find.byKey(ValueKey('settings-category:$title'));
    Finder named(String title) =>
        find.descendant(of: _sheetHeader.last, matching: find.text(title));
    bool selected(WidgetTester tester, String title) =>
        tester.getSemantics(row(title)).flagsCollection.isSelected ==
        Tristate.isTrue;

    testWidgets('the list stays beside the open page, under one Close button', (
      tester,
    ) async {
      await _openSheet(tester, size: tablet);
      expect(list, findsOneWidget);
      expect(_sheetHeader, findsNWidgets(2));
      expect(named('Appearance'), findsOneWidget);
      expect(selected(tester, 'Appearance'), isTrue);
      expect(findByTooltip('Close'), findsOneWidget);
      expect(findByTooltip('Back'), findsNothing);
      final close = tester.getRect(findByTooltip('Close'));
      expect(close.right, greaterThan(tablet.width - 24));

      await tester.tap(row('Playback'));
      await tester.pumpAndSettle();
      expect(named('Playback'), findsOneWidget);
      expect(selected(tester, 'Playback'), isTrue);
      expect(selected(tester, 'Appearance'), isFalse);
      expect(tester.getRect(findByTooltip('Close')), close);
      expect(tester.getSize(row('Lyrics')).height, greaterThanOrEqualTo(44));
      expect(tester.takeException(), isNull);
    });

    testWidgets('Back closes what the page opened, then the sheet', (
      tester,
    ) async {
      await _openSheet(tester, size: tablet);
      await tester.tap(row('Playback'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Equalizer'));
      await tester.pumpAndSettle();
      expect(named('Equalizer'), findsOneWidget);
      expect(list, findsOneWidget);
      expect(
        tester.getRect(findByTooltip('Back')).left,
        greaterThan(tester.getRect(list).right),
      );

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(named('Playback'), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_sheetHeader, findsNothing);
      expect(find.text('Open'), findsOneWidget);
    });

    testWidgets('another category leaves the pages of the last one', (
      tester,
    ) async {
      await _openSheet(tester, size: tablet);
      await tester.tap(row('Playback'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Equalizer'));
      await tester.pumpAndSettle();
      await tester.tap(row('Lyrics'));
      await tester.pumpAndSettle();
      expect(named('Lyrics'), findsOneWidget);
      expect(findByTooltip('Back'), findsNothing);

      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_sheetHeader, findsNothing);
    });

    testWidgets('a found setting opens beside the results', (tester) async {
      await _openSheet(tester, size: tablet);
      await tester.enterText(find.byType(EditableText), 'equalizer');
      // The keyboard leaves the sheet its two panes.
      tester.view.viewInsets = const FakeViewPadding(bottom: 400);
      await tester.pumpAndSettle();
      final result = find.byKey(
        const ValueKey('settings-search:Playback:Equalizer'),
      );
      expect(result, findsOneWidget);
      await tester.tap(result);
      await tester.pumpAndSettle();
      expect(named('Playback'), findsOneWidget);
      expect(result, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final pane in ['list', 'page']) {
      testWidgets('a drag down at the top of the $pane dismisses the sheet', (
        tester,
      ) async {
        await _openSheet(tester, size: tablet);
        final views = find.byType(CustomScrollView);
        await tester.fling(
          pane == 'list' ? views.first : views.last,
          const Offset(0, 300),
          1500,
        );
        await tester.pumpAndSettle();
        expect(_sheetHeader, findsNothing);
      });
    }

    testWidgets('large text and a narrow sheet fit', (tester) async {
      await _openSheet(tester, size: tablet.flipped, textScale: 2);
      expect(list, findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    for (final size in [const Size(852, 393), const Size(600, 960)]) {
      testWidgets('$size keeps one column', (tester) async {
        await _openSheet(tester, size: size);
        expect(list, findsNothing);
        expect(_sheetHeader, findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  });

  group('with real glyph widths', () {
    // The test font draws every letter a full em wide.
    setUpAll(() async {
      for (final (family, asset) in [
        ('Google Sans Flex', 'assets/fonts/GoogleSansFlex.ttf'),
        ('Inter', 'assets/fonts/InterVariable.ttf'),
      ]) {
        await (FontLoader(family)..addFont(rootBundle.load(asset))).load();
      }
    });

    // A paired computer's page once read 'What MacBook Pro ...' at 1.3.
    for (final (width, scale) in [
      (360.0, 1.0),
      (390.0, 1.0),
      (412.0, 1.0),
      (360.0, 1.3),
    ]) {
      testWidgets('a ${width.round()} dp sheet at $scale names a paired '
          'computer\'s page whole', (tester) async {
        await _openSheet(tester, size: Size(width, 844), scale: scale);
        final title = lookupAppLocalizations(
          const Locale('en'),
        ).linkComputerPermissionsTitle('MacBook Pro');
        unawaited(
          Navigator.of(tester.element(find.text('Appearance'))).push(
            MaterialPageRoute<void>(
              builder: (_) => Scaffold(
                body: CustomScrollView(
                  slivers: [AppSliverHeader.page(title: title)],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final text = find.descendant(
          of: _sheetHeader,
          matching: find.text(title),
        );
        expect(
          tester.renderObject<RenderParagraph>(text).didExceedMaxLines,
          isFalse,
        );
        // Within the row, beside Back.
        final rect = tester.getRect(text);
        final row = tester.getRect(
          find.descendant(
            of: _sheetHeader,
            matching: find.byType(NavigationToolbar),
          ),
        );
        final back = tester.getRect(findByTooltip('Back'));
        expect(rect.left, greaterThanOrEqualTo(back.right));
        expect(rect.right, lessThanOrEqualTo(row.right));
        expect(rect.top, greaterThanOrEqualTo(row.top));
        expect(rect.bottom, lessThanOrEqualTo(row.bottom));
        expect(tester.takeException(), isNull);
      });
    }
  });
}
