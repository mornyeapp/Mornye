import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/settings_category_row.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';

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

Finder _slot(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(Align));

/// A switch with one dependent row, then an ordinary row.
class _Group extends StatefulWidget {
  const _Group();

  @override
  State<_Group> createState() => _GroupState();
}

class _GroupState extends State<_Group> {
  bool _on = false;

  @override
  Widget build(BuildContext context) => SettingsRevealGroup(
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
      const SettingsItem(title: 'Last'),
    ],
  );
}

void main() {
  testWidgets('a dependent row follows its parent switch', (tester) async {
    await _pump(tester, const _Group());
    expect(find.byType(SettingsSearchTarget), findsNothing);
    expect(find.text('Dependent'), findsNothing);

    await tester.tap(find.text('Parent'));
    await tester.pump();
    // It grows in rather than appearing at full height.
    await tester.pump(const Duration(milliseconds: 40));
    final growing = tester.getSize(_slot('Dependent'));
    await tester.pumpAndSettle();
    final grown = tester.getSize(_slot('Dependent'));
    expect(growing.height, lessThan(grown.height));

    await tester.tap(find.text('Parent'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 40));
    // It leaves with motion too, and the row after it stays.
    expect(
      tester.getSize(_slot('Dependent')).height,
      inExclusiveRange(0, grown.height),
    );
    await tester.pumpAndSettle();
    expect(find.text('Dependent'), findsNothing);
    expect(find.text('Last'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reduced motion shows a dependent row at once', (tester) async {
    await _pump(tester, const _Group(), reduceMotion: true);
    await tester.tap(find.text('Parent'));
    await tester.pump();
    final align = tester.widget<Align>(_slot('Dependent'));
    expect(align.heightFactor, 1);
  });

  testWidgets('a search result on a hidden row shows it', (tester) async {
    await _pump(
      tester,
      const SettingsSearchHighlightScope(
        targetLabel: 'Dependent',
        child: _Group(),
      ),
    );
    expect(find.text('Dependent'), findsOneWidget);
  });

  testWidgets('a search result elsewhere leaves hidden rows hidden', (
    tester,
  ) async {
    await _pump(
      tester,
      const SettingsSearchHighlightScope(
        targetLabel: 'Parent',
        child: _Group(),
      ),
    );
    expect(
      find.byKey(const ValueKey('settings-highlight:Parent')),
      findsOneWidget,
    );
    expect(find.text('Dependent'), findsNothing);
  });

  testWidgets('a group whose every row is hidden draws nothing', (
    tester,
  ) async {
    await _pump(
      tester,
      const SettingsRevealGroup(
        children: [
          SettingsReveal(visible: false, child: SettingsItem(title: 'Hidden')),
        ],
      ),
    );
    expect(find.byType(SettingsGroup), findsNothing);
    expect(tester.takeException(), isNull);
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
      tester.getSemantics(find.text('Sound')),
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
