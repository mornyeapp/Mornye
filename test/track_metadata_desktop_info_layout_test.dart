import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoTextField;
import 'package:flutter/gestures.dart'
    show PointerDeviceKind, kPressTimeout, kSecondaryMouseButton;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/screens/track_metadata_screen.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_info_section.dart';
import 'package:mornye/widgets/expressive_pressable.dart';
import 'package:mornye/widgets/metadata_barcode.dart';
import 'package:mornye/widgets/metadata_text_field.dart';
import 'package:mornye/widgets/mornye_metadata_row.dart';
import 'package:mornye/widgets/settings_group.dart';

Widget _app(ThemeData theme, Widget home) => ProviderScope(
  child: MaterialApp(
    theme: theme,
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: home,
  ),
);

void _noop() {}

final _item = LocalLibraryItem(
  id: '/music/night-drive.flac',
  filePath: '/music/night-drive.flac',
  trackName: 'Night Drive',
  artistName: 'Some Band',
  albumName: 'Far Roads',
  genre: 'Dream pop',
  scannedAt: DateTime(2026),
);

Future<void> _pumpPage(
  WidgetTester tester, {
  required bool desktop,
  required ThemeData theme,
  Size size = const Size(1400, 1000),
}) async {
  debugDesktopPlatformOverride = desktop;
  addTearDown(() => debugDesktopPlatformOverride = null);
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(_app(theme, TrackMetadataScreen(localItem: _item)));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('Mornye on a computer lists the facts as labeled rows on the '
      'window', (tester) async {
    await _pumpPage(
      tester,
      desktop: true,
      theme: MornyeTheme.build(Brightness.dark),
    );

    expect(find.byType(DesktopInfoSection), findsWidgets);
    expect(find.byType(MornyeMetadataRow), findsNothing);

    final heading = tester.widget<Text>(find.text('Metadata'));
    expect(heading.style?.fontSize, 15);
    expect(heading.style?.fontWeight, FontWeight.w600);

    final label = find.text('Track name');
    final labelText = tester.widget<Text>(label);
    expect(labelText.style?.fontSize, 12);
    expect(labelText.textAlign, TextAlign.end);
    final column = tester.getRect(
      find.ancestor(of: label, matching: find.byType(SizedBox)).first,
    );
    expect(column.width, desktopInfoLabelWidth);

    final value = find.descendant(
      of: find.byType(DesktopInfoRow),
      matching: find.text('Far Roads'),
    );
    expect(tester.widget<Text>(value).style?.fontSize, 13);
    // The value starts in its own column, right of the labels.
    expect(
      tester.getTopLeft(value).dx,
      moreOrLessEquals(column.right + desktopInfoLabelGap, epsilon: 0.5),
    );

    // No card fill behind the rows.
    final fill = MornyeTheme.controlFill(tester.element(label));
    expect(
      find.ancestor(
        of: label,
        matching: find.byWidgetPredicate(
          (widget) => widget is Material && widget.color == fill,
        ),
      ),
      findsNothing,
    );

    // The compact header's cover.
    expect(tester.getSize(find.byType(Hero).first), const Size(136, 136));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Mornye on a phone keeps its stacked rows in cards', (
    tester,
  ) async {
    await _pumpPage(
      tester,
      desktop: false,
      theme: MornyeTheme.build(Brightness.dark),
      size: const Size(800, 1600),
    );

    expect(find.byType(DesktopInfoSection), findsNothing);
    expect(find.byType(DesktopInfoRow), findsNothing);
    expect(find.byType(MornyeMetadataRow), findsWidgets);
    final label = find.text('Track name');
    final fill = MornyeTheme.controlFill(tester.element(label));
    expect(
      find.ancestor(
        of: label,
        matching: find.byWidgetPredicate(
          (widget) => widget is Material && widget.color == fill,
        ),
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Material on a computer keeps its cards', (tester) async {
    await _pumpPage(
      tester,
      desktop: true,
      theme: ThemeData.dark(useMaterial3: true),
    );

    expect(find.byType(DesktopInfoSection), findsNothing);
    expect(find.byType(DesktopInfoRow), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final desktop in [true, false]) {
    testWidgets('a Material ${desktop ? 'computer' : 'phone'} right click on '
        'a fact offers the copies of its long press', (tester) async {
      await _pumpPage(
        tester,
        desktop: desktop,
        theme: ThemeData.dark(useMaterial3: true),
      );
      await tester.ensureVisible(find.text('Dream pop'));
      await tester.pump();
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('Dream pop')),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      final shown = desktop ? findsOneWidget : findsNothing;
      expect(find.text('Copy value'), shown);
      expect(find.text('Copy field and value'), shown);
      expect(find.text('Copy all metadata'), shown);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  for (final desktop in [true, false]) {
    testWidgets('an editor field on a ${desktop ? 'computer' : 'phone'}', (
      tester,
    ) async {
      debugDesktopPlatformOverride = desktop;
      addTearDown(() => debugDesktopPlatformOverride = null);
      final controller = TextEditingController(text: 'Night Drive');
      addTearDown(controller.dispose);
      final theme = MornyeTheme.build(Brightness.dark);
      await tester.pumpWidget(
        _app(
          theme,
          Scaffold(
            body: Column(
              children: [
                MetadataTextField(theme.colorScheme, 'Title', controller),
                const MetadataBarcode(value: '0123456789012', label: 'UPC'),
              ],
            ),
          ),
        ),
      );

      final label = find.text('Title');
      if (desktop) {
        // A right-aligned label beside a thin-rimmed field.
        expect(find.byType(CupertinoTextField), findsNothing);
        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.style?.fontSize, 13);
        final rim = field.decoration?.enabledBorder as OutlineInputBorder;
        expect(rim.borderSide.width, 0.5);
        expect(tester.widget<Text>(label).textAlign, TextAlign.end);
        expect(
          tester.getTopLeft(find.byType(TextField)).dx,
          greaterThanOrEqualTo(metadataEditorLabelWidth),
        );
      } else {
        expect(find.byType(CupertinoTextField), findsOneWidget);
        expect(
          tester.getTopLeft(label).dy,
          lessThan(tester.getTopLeft(find.byType(CupertinoTextField)).dy),
        );
      }
      // The barcode keeps its titled card unless asked to be compact.
      expect(find.text('UPC'), findsOneWidget);
    });
  }

  testWidgets('a barcode gives under a press as the rows around it do', (
    tester,
  ) async {
    Future<InkWell> pump(ThemeData theme, {required bool boxed}) async {
      const barcode = MetadataBarcode(
        value: '0123456789012',
        label: 'UPC',
        onCopy: _noop,
      );
      await tester.pumpWidget(
        _app(
          theme,
          Scaffold(
            body: ListView(
              children: [
                if (boxed)
                  const SettingsGroup(connected: true, children: [barcode])
                else
                  barcode,
              ],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.widget<InkWell>(
        find.descendant(
          of: find.byType(MetadataBarcode),
          matching: find.byType(InkWell),
        ),
      );
    }

    final material = ThemeData.dark(useMaterial3: true);
    // In a connected box the box takes the press.
    final boxed = await pump(material, boxed: true);
    expect(boxed.onHighlightChanged, isNotNull);
    expect(
      find.descendant(
        of: find.byType(MetadataBarcode),
        matching: find.byType(ExpressivePressable),
      ),
      findsNothing,
    );
    // On a card of its own the titled plate gives.
    final alone = await pump(material, boxed: false);
    expect(alone.onHighlightChanged, isNotNull);
    expect(
      find.descendant(
        of: find.byType(MetadataBarcode),
        matching: find.byType(ExpressivePressable),
      ),
      findsOneWidget,
    );
    final plate = find.text('0123456789012');
    final gesture = await tester.startGesture(tester.getCenter(plate));
    await tester.pump(kPressTimeout);
    // Frame by frame, as a screen draws: in a scroll view the press
    // deepens after its first frames, which one long pump skips.
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(
      tester.getRect(plate).width,
      lessThan(tester.renderObject<RenderBox>(plate).size.width),
    );
    await gesture.up();
    await tester.pumpAndSettle();
    // Mornye keeps the ink alone.
    final mornye = await pump(MornyeTheme.build(Brightness.dark), boxed: false);
    expect(mornye.onHighlightChanged, isNull);
  });

  testWidgets('a compact barcode shows only its plate', (tester) async {
    await tester.pumpWidget(
      _app(
        MornyeTheme.build(Brightness.dark),
        const Scaffold(
          body: MetadataBarcode(
            value: '0123456789012',
            label: 'UPC',
            compact: true,
          ),
        ),
      ),
    );
    expect(find.text('UPC'), findsNothing);
    expect(find.text('0123456789012'), findsOneWidget);
  });
}
