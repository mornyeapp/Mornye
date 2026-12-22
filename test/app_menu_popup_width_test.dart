import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_menu_button.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';

// Wider than the menu's usual 224dp beside an icon button, as on a phone.
const _long = 'Hide Translation Lines';

Future<void> _openMenu(WidgetTester tester, List<String> labels) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.bottomRight,
          child: Builder(
            builder: (context) => IconButton(
              icon: const Icon(Icons.more_vert),
              onPressed: () => showAppMenuPopup<String>(
                context: context,
                preferAbove: true,
                items: [
                  for (final label in labels)
                    AppMenuItem(
                      value: label,
                      label: label,
                      leading: const Icon(Icons.translate),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byIcon(Icons.more_vert));
  await tester.pumpAndSettle();
}

bool _cut(WidgetTester tester, String label) {
  final paragraph = tester.renderObject<RenderParagraph>(find.text(label));
  return paragraph.didExceedMaxLines;
}

void main() {
  testWidgets('a long label widens the menu instead of being cut', (
    tester,
  ) async {
    await _openMenu(tester, ['Edit lyrics', _long]);
    expect(find.text(_long), findsOneWidget);
    expect(_cut(tester, _long), isFalse);
  });

  testWidgets('a context menu widens to a long label too', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => IconButton(
                icon: const Icon(Icons.more_vert),
                onPressed: () => showContextMenu(
                  context,
                  position: const Offset(200, 200),
                  groups: [
                    [
                      ContextMenuAction(
                        icon: Icons.translate,
                        label: _long,
                        onSelected: () {},
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    expect(find.text(_long), findsOneWidget);
    expect(_cut(tester, _long), isFalse);
  });

  for (final measured in [false, true]) {
    testWidgets('menu without motion opens on its button at interface size 0.8 '
        '(screen anchor: $measured)', (tester) async {
      // A tablet: a phone opens these rows as a sheet.
      tester.view.physicalSize = const Size(820, 1180);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: true),
            child: AdaptiveUiScaler(userScale: 0.8, child: child!),
          ),
          home: Scaffold(
            body: Align(
              alignment: const Alignment(0.6, 0.2),
              child: Builder(
                builder: (context) => IconButton(
                  icon: const Icon(Icons.more_vert),
                  onPressed: () {
                    final box = context.findRenderObject()! as RenderBox;
                    showAppMenuPopup<String>(
                      context: context,
                      fallbackAnchor: measured
                          ? box.localToGlobal(Offset.zero) & box.size
                          : null,
                      items: const [AppMenuItem(value: 'e', label: 'Edit')],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      final button = tester.getRect(find.byType(IconButton));
      final menu = tester.getRect(
        find
            .ancestor(of: find.text('Edit'), matching: find.byType(Material))
            .first,
      );
      expect(menu.top, moreOrLessEquals(button.top, epsilon: 1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a menu without motion checks its chosen row', (tester) async {
    tester.view.physicalSize = const Size(820, 1180);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: true),
          child: child!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => IconButton(
              icon: const Icon(Icons.more_vert),
              onPressed: () => showAppMenuPopup<String>(
                context: context,
                items: const [
                  AppMenuItem(value: 'a', label: 'Newest', selected: true),
                  AppMenuItem(value: 'b', label: 'Oldest', selected: false),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byIcon(Icons.more_vert));
    await tester.pumpAndSettle();
    final check = find.byWidgetPredicate(
      (widget) => widget is AppIcon && widget.icon == Icons.check,
    );
    expect(check, findsOneWidget);
    expect(
      tester.getCenter(check).dy,
      moreOrLessEquals(tester.getCenter(find.text('Newest')).dy, epsilon: 2),
    );
  });

  testWidgets('short labels keep the menu at its usual width', (tester) async {
    await _openMenu(tester, ['Edit', 'Share']);
    final width = tester.getSize(find.text('Share')).width;
    expect(_cut(tester, 'Share'), isFalse);
    expect(width, lessThan(120));
  });
}
