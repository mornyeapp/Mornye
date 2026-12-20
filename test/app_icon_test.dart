import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_3_expressive/material_3_expressive.dart';
import 'package:mornye_symbols/symbols.dart';
import 'package:mornye/theme/material_symbols.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/motion/glyph_swap.dart';

Widget _host(Widget child, {bool mornye = false, bool reduceMotion = false}) {
  return MaterialApp(
    theme: ThemeData(extensions: [if (mornye) const MornyeTheme()]),
    home: MediaQuery(
      data: MediaQueryData(disableAnimations: reduceMotion),
      child: Scaffold(body: Center(child: child)),
    ),
  );
}

Icon _drawnIcon(WidgetTester tester) =>
    tester.widget<Icon>(find.byType(Icon).first);

void main() {
  test('legacy icons keep their filled or outlined meaning', () {
    expect(materialSymbolFor(Icons.favorite), (
      icon: Symbols.favorite_rounded,
      filled: true,
    ));
    expect(materialSymbolFor(Icons.favorite_border), (
      icon: Symbols.favorite_rounded,
      filled: false,
    ));
    expect(materialSymbolFor(Icons.delete_outline)?.filled, isFalse);
    expect(materialSymbolFor(Icons.home_outlined)?.filled, isFalse);
    expect(materialSymbolFor(Icons.album_rounded)?.filled, isTrue);
    expect(materialSymbolFor(Icons.warning_amber_rounded)?.filled, isFalse);
    expect(materialSymbolFor(Icons.drive_file_move_outlined), (
      icon: Symbols.drive_file_move_rounded,
      filled: false,
    ));
    // The App settings rows: outlined like the rest of Settings.
    expect(materialSymbolFor(Icons.system_update_outlined), (
      icon: Symbols.system_update_rounded,
      filled: false,
    ));
    expect(materialSymbolFor(Icons.delete_forever_outlined), (
      icon: Symbols.delete_forever_rounded,
      filled: false,
    ));
  });

  test('unmapped and non-Material icons have no symbol', () {
    expect(materialSymbolFor(null), isNull);
    expect(materialSymbolFor(Icons.telegram), isNull);
    expect(materialSymbolFor(CupertinoIcons.heart), isNull);
  });

  testWidgets('Material draws the rounded symbol with the legacy fill', (
    tester,
  ) async {
    await tester.pumpWidget(_host(const AppIcon(Icons.favorite_border)));
    final icon = _drawnIcon(tester);
    expect(icon.icon, Symbols.favorite_rounded);
    expect(icon.fill, 0);

    await tester.pumpWidget(_host(const AppIcon(Icons.favorite, size: 18)));
    final filled = _drawnIcon(tester);
    expect(filled.fill, 1);
    expect(filled.opticalSize, 20);
  });

  testWidgets('Mornye keeps the original glyph or its Cupertino mapping', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(const AppIcon(Icons.favorite_border), mornye: true),
    );
    expect(_drawnIcon(tester).icon, Icons.favorite_border);

    await tester.pumpWidget(
      _host(const AppIcon.adaptive(Icons.favorite), mornye: true),
    );
    await tester.pumpAndSettle();
    expect(_drawnIcon(tester).icon, CupertinoIcons.heart_fill);
  });

  testWidgets('symbolIconWidget converts plain icons only', (tester) async {
    const plain = Icon(Icons.close, size: 20);
    expect(symbolIconWidget(plain), isA<AppIcon>());
    const other = SizedBox();
    expect(identical(symbolIconWidget(other), other), isTrue);
  });

  testWidgets('a swapping glyph keeps the symbol of its glyph', (tester) async {
    const key = ValueKey('swap');
    final swapped = symbolIconWidget(
      const GlyphSwap(
        key: key,
        value: true,
        kind: GlyphSwapKind.love,
        child: Icon(Icons.favorite, size: 20),
      ),
    );
    expect(swapped, isA<GlyphSwap>());
    swapped as GlyphSwap;
    expect(swapped.key, key);
    expect(swapped.value, isTrue);
    expect(swapped.kind, GlyphSwapKind.love);
    expect(swapped.child, isA<AppIcon>());
    expect((swapped.child as AppIcon).icon, Icons.favorite);
    // Anything else in the swap stays as it is.
    const spinner = GlyphSwap(value: 1, child: SizedBox());
    expect(identical(symbolIconWidget(spinner), spinner), isTrue);
    // Mornye draws the Cupertino glyph, as for the glyph alone.
    await tester.pumpWidget(
      MaterialApp(
        theme: MornyeTheme.build(Brightness.light),
        home: AppIconButton(
          onPressed: () {},
          icon: const GlyphSwap(value: true, child: Icon(Icons.favorite)),
        ),
      ),
    );
    final glyph = tester.widget<Icon>(
      find.descendant(of: find.byType(GlyphSwap), matching: find.byType(Icon)),
    );
    expect(glyph.icon, CupertinoIcons.heart_fill);
  });

  testWidgets('AppIconButton uses the expressive button for default sizes', (
    tester,
  ) async {
    var taps = 0;
    await tester.pumpWidget(
      _host(
        AppIconButton(
          tooltip: 'Close',
          icon: const Icon(Icons.close),
          onPressed: () => taps++,
        ),
      ),
    );
    expect(find.byType(M3EIconButton), findsOneWidget);
    // M3EIconButton builds its own IconButton; no other may be built.
    expect(
      find.byType(IconButton),
      findsExactly(
        tester
            .widgetList(
              find.descendant(
                of: find.byType(M3EIconButton),
                matching: find.byType(IconButton),
              ),
            )
            .length,
      ),
    );
    expect(_drawnIcon(tester).icon, Symbols.close_rounded);
    await tester.tap(find.byType(M3EIconButton));
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('AppIconButton keeps IconButton for dense, Mornye and reduced '
      'motion layouts', (tester) async {
    Widget button({EdgeInsets? padding}) => AppIconButton(
      tooltip: 'Close',
      icon: const Icon(Icons.close),
      padding: padding,
      onPressed: () {},
    );

    await tester.pumpWidget(_host(button(padding: EdgeInsets.zero)));
    expect(find.byType(IconButton), findsOneWidget);
    expect(find.byType(M3EIconButton), findsNothing);

    // MaterialApp animates theme changes; settle before reading the theme.
    await tester.pumpWidget(_host(button(), mornye: true));
    await tester.pumpAndSettle();
    expect(find.byType(IconButton), findsOneWidget);
    expect(_drawnIcon(tester).icon, CupertinoIcons.xmark);

    await tester.pumpWidget(_host(button(), reduceMotion: true));
    await tester.pumpAndSettle();
    expect(find.byType(IconButton), findsOneWidget);
  });
}
