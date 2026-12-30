import 'package:flutter/rendering.dart' show debugOnProfilePaint;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/metadata_editor_fields.dart';

void main() {
  setUp(() => debugDesktopPlatformOverride = false);
  tearDown(() => debugDesktopPlatformOverride = null);
  const frame = Duration(microseconds: 8333);

  for (final (name, theme, boxed) in [
    ('phone', AppTheme.dark(), true),
    ('advanced', AppTheme.dark(), false),
    ('Cupertino', MornyeTheme.build(Brightness.light), true),
  ]) {
    testWidgets(
      'keep fields under the folding edge on a quick reversal ($name)',
      (tester) async {
        tester.view.physicalSize = const Size(420, 900);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final expanded = ValueNotifier(false);
        addTearDown(expanded.dispose);
        var taps = 0;
        final focus = FocusNode();
        addTearDown(focus.dispose);
        final input = TextEditingController(text: 'Local label');
        addTearDown(input.dispose);
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: SingleChildScrollView(
                child: ValueListenableBuilder(
                  valueListenable: expanded,
                  builder: (context, open, _) => MetadataEditorSectionCard(
                    title: 'Advanced',
                    colorScheme: theme.colorScheme,
                    icon: Icons.tune,
                    boxed: boxed,
                    expanded: open,
                    onHeaderTap: () => expanded.value = !open,
                    children: [
                      if (open) ...[
                        TextButton(
                          onPressed: () => taps++,
                          child: const Text('Check'),
                        ),
                        TextField(controller: input, focusNode: focus),
                        const SizedBox(height: 180),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
        final header = find.text('Advanced');
        final button = find.text('Check');
        final card = find.byType(MetadataEditorSectionCard);
        double height() => tester.getSize(card).height;
        final closed = height();
        await tester.tap(header);
        await tester.pump();
        await tester.pump(frame);
        final label = tester.renderObject(button);
        var paints = 0;
        final previous = debugOnProfilePaint;
        debugOnProfilePaint = (object) {
          if (identical(object, label)) paints++;
        };
        try {
          for (var i = 0; i < 12; i++) {
            await tester.pump(frame);
          }
        } finally {
          debugOnProfilePaint = previous;
        }
        expect(paints, 0);
        await tester.pumpAndSettle();
        final open = height();
        final rect = tester.getRect(button);
        expect(find.semantics.byLabel('Check'), findsOne);
        final field = tester.state<EditableTextState>(
          find.byType(EditableText),
        );
        expect(open, greaterThan(closed + 180));
        final held = await tester.startGesture(rect.center);
        await tester.tap(header);
        await tester.pump();
        await held.up();
        await tester.pump(frame);
        expect(button, findsOneWidget);
        expect(tester.getRect(button), rect);
        expect(button.hitTestable(), findsNothing);
        expect(find.semantics.byLabel('Check'), findsNothing);
        expect(focus.canRequestFocus, isFalse);
        expect(taps, 0);
        for (var i = 0; i < 5; i++) {
          await tester.pump(frame);
        }
        final middle = height();
        expect(middle, inExclusiveRange(closed, open));
        await tester.tap(header);
        await tester.pump();
        expect(height(), closeTo(middle, 0.01));
        expect(tester.getRect(button), rect);
        expect(
          tester.state<EditableTextState>(find.byType(EditableText)),
          same(field),
        );
        await tester.pump(frame);
        expect(height(), greaterThan(middle));
        await tester.pumpAndSettle();
        expect(height(), open);
        await tester.tap(button);
        expect(taps, 1);
        await tester.tap(header);
        await tester.pumpAndSettle();
        expect(height(), closed);
        expect(button, findsNothing);
        // A second tap can arrive before the first animation tick.
        await tester.tap(header);
        await tester.pump();
        await tester.tap(header);
        await tester.pumpAndSettle();
        expect(height(), closed);
        expect(button, findsNothing);
        await tester.tap(header);
        await tester.pump();
        await tester.pump(frame);
        expect(height(), inExclusiveRange(closed, open));
        final dispatcher = tester.platformDispatcher;
        addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
        dispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        await tester.pump();
        expect(height(), open);
        await tester.tap(header);
        await tester.pump();
        expect(height(), closed);
        expect(button, findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
