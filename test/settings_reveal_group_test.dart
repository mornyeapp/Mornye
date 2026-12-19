import 'package:flutter/rendering.dart' show SemanticsNode;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/settings_category_row.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_page_intro.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';

import 'support/settings_advanced.dart';

Future<void> _pump(
  WidgetTester tester,
  Widget child, {
  bool reduceMotion = false,
}) async {
  tester.view.physicalSize = const Size(400, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      locale: const Locale('en'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: child!,
      ),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
  await tester.pumpAndSettle();
}

/// A switch with one dependent row and one rare row behind Advanced.
class _Group extends StatefulWidget {
  const _Group();

  @override
  State<_Group> createState() => _GroupState();
}

class _GroupState extends State<_Group> {
  bool _on = false;

  @override
  Widget build(BuildContext context) => SettingsRevealGroup(
    advanced: const [SettingsItem(title: 'Rare option')],
    children: [
      SettingsSwitchItem(
        title: 'Parent',
        value: _on,
        onChanged: (value) => setState(() => _on = value),
      ),
      SettingsReveal(
        visible: _on,
        child: const SettingsItem(title: 'Dependent'),
      ),
    ],
  );
}

void main() {
  testWidgets('a dependent row follows its parent switch', (tester) async {
    await _pump(tester, const _Group());
    expect(find.text('Dependent'), findsNothing);

    await tester.tap(find.text('Parent'));
    await tester.pump();
    // It grows in rather than appearing at full height.
    await tester.pump(const Duration(milliseconds: 40));
    final growing = tester.getSize(
      find.ancestor(of: find.text('Dependent'), matching: find.byType(Align)),
    );
    await tester.pumpAndSettle();
    final grown = tester.getSize(
      find.ancestor(of: find.text('Dependent'), matching: find.byType(Align)),
    );
    expect(growing.height, lessThan(grown.height));

    await tester.tap(find.text('Parent'));
    await tester.pumpAndSettle();
    expect(find.text('Dependent'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion shows a dependent row at once', (tester) async {
    await _pump(tester, const _Group(), reduceMotion: true);
    await tester.tap(find.text('Parent'));
    await tester.pump();
    final align = tester.widget<Align>(
      find.ancestor(of: find.text('Dependent'), matching: find.byType(Align)),
    );
    expect(align.heightFactor, 1);
  });

  testWidgets('Advanced starts closed and says how much it holds', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _pump(tester, const _Group());
    expect(find.text('Rare option'), findsNothing);
    expect(find.text('Advanced'), findsOneWidget);
    expect(find.text('1 more option'), findsOneWidget);
    expect(
      tester.getSemantics(find.byKey(settingsAdvancedKey)),
      isSemantics(label: 'Advanced\n1 more option', isExpanded: false),
    );
    expect(
      tester.getSize(find.byKey(settingsAdvancedKey)).height,
      greaterThanOrEqualTo(48),
    );

    await openSettingsAdvanced(tester);
    expect(find.text('Rare option'), findsOneWidget);
    expect(find.text('1 more option'), findsNothing);
    expect(
      tester.getSemantics(find.byKey(settingsAdvancedKey)),
      isSemantics(label: 'Advanced', isExpanded: true),
    );
    semantics.dispose();
  });

  testWidgets('a search result inside Advanced opens it', (tester) async {
    await _pump(
      tester,
      const SettingsSearchHighlightScope(
        targetLabel: 'Rare option',
        child: _Group(),
      ),
    );
    expect(find.text('Rare option'), findsOneWidget);
  });

  testWidgets('a search result elsewhere leaves Advanced closed', (
    tester,
  ) async {
    await _pump(
      tester,
      const SettingsSearchHighlightScope(
        targetLabel: 'Parent',
        child: _Group(),
      ),
    );
    expect(find.text('Rare option'), findsNothing);
  });

  testWidgets('the intro reads its sentence only', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(
      tester,
      const SettingsPageIntro(icon: Icons.tune, text: 'What this page is for.'),
    );
    // The badge adds nothing: the sentence is the only label.
    final labels = <String>[];
    void visit(SemanticsNode node) {
      if (node.label.isNotEmpty) labels.add(node.label);
      node.visitChildren((child) {
        visit(child);
        return true;
      });
    }

    visit(tester.getSemantics(find.byType(SettingsPageIntro)));
    expect(labels, ['What this page is for.']);
    semantics.dispose();
  });

  testWidgets('a category row is one labelled button of 48 dp or more', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    var taps = 0;
    await _pump(
      tester,
      SettingsGroup(
        children: [
          SettingsCategoryRow(
            icon: Icons.tune,
            title: 'Sound',
            description: 'How music sounds',
            onTap: () => taps++,
          ),
          SettingsCategoryRow(
            icon: Icons.tune,
            title: 'Look',
            description: 'How it looks',
            onTap: () {},
          ),
        ],
      ),
    );
    final row = find.byType(SettingsCategoryRow).first;
    expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
    expect(
      tester.getSemantics(row),
      isSemantics(label: 'Sound\nHow music sounds', hasTapAction: true),
    );
    await tester.tap(row);
    expect(taps, 1);
    semantics.dispose();
  });

  testWidgets('previews are left out of semantics', (tester) async {
    final semantics = tester.ensureSemantics();
    await _pump(
      tester,
      const Column(
        children: [
          SettingsPreviewRow(
            child: TransitionPreview(mode: TransitionPreviewMode.blend),
          ),
          SettingsPreviewRow(child: LevelingPreview(on: true)),
          SettingsPreviewRow(
            height: 112,
            child: PlayerCoverPreview(
              fullScreen: true,
              size: 0.8,
              fade: 'long',
              whole: true,
            ),
          ),
        ],
      ),
    );
    for (final preview in find.byType(SettingsPreviewRow).evaluate()) {
      final node = tester.getSemantics(find.byWidget(preview.widget));
      expect(node.label, isEmpty);
    }
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });
}
