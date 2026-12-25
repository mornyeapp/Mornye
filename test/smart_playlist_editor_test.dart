import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/library_database_models.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/models/smart_playlist.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/smart_playlist_provider.dart';
import 'package:mornye/screens/smart_playlist_editor_screen.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/smart_playlist_labels.dart';
import 'package:mornye/widgets/app_choice_chip.dart';
import 'package:mornye/widgets/create_playlist_sheet.dart';
import 'package:mornye/widgets/desktop/desktop_push_button.dart';
import 'package:mornye/widgets/settings_form_choice.dart'
    show SettingsFormPopUp;
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/smart_rule_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/tooltip_finder.dart';

const _fields = [
  SmartRuleField(
    SmartRuleFields.genre,
    [
      SmartRuleOperator(SmartRuleOperators.isValue, SmartRuleInput.text),
      SmartRuleOperator(SmartRuleOperators.contains, SmartRuleInput.text),
      // A comparison this editor has no words for.
      SmartRuleOperator('sounds_like', SmartRuleInput.text),
    ],
    suggestions: ['Rock', 'Jazz', 'Ambient'],
  ),
  SmartRuleField(SmartRuleFields.year, [
    SmartRuleOperator(SmartRuleOperators.isValue, SmartRuleInput.year),
    SmartRuleOperator(SmartRuleOperators.before, SmartRuleInput.year),
    SmartRuleOperator(
      SmartRuleOperators.between,
      SmartRuleInput.year,
      values: 2,
    ),
  ]),
  SmartRuleField(SmartRuleFields.loved, [
    SmartRuleOperator(
      SmartRuleOperators.isTrue,
      SmartRuleInput.none,
      values: 0,
    ),
    SmartRuleOperator(
      SmartRuleOperators.isFalse,
      SmartRuleInput.none,
      values: 0,
    ),
  ]),
  SmartRuleField(SmartRuleFields.dateAdded, [
    SmartRuleOperator(SmartRuleOperators.inLast, SmartRuleInput.days),
    SmartRuleOperator(SmartRuleOperators.notInLast, SmartRuleInput.days),
  ]),
  SmartRuleField(SmartRuleFields.lastPlayed, [
    SmartRuleOperator(SmartRuleOperators.inLast, SmartRuleInput.days),
    SmartRuleOperator(SmartRuleOperators.never, SmartRuleInput.none, values: 0),
  ]),
  // A field this editor has no name for.
  SmartRuleField('mood', [
    SmartRuleOperator(SmartRuleOperators.isValue, SmartRuleInput.text),
  ]),
];

class _Backend implements SmartPlaylistBackend {
  final counted = <SmartPlaylistRules>[];
  final saved = <SmartPlaylist>[];
  List<SmartRuleIssue> Function(SmartPlaylistRules rules)? issues;
  bool failSave = false;

  @override
  Future<List<SmartRuleField>> fields() async => _fields;

  @override
  Future<List<SmartRuleIssue>> validate(SmartPlaylistRules rules) async =>
      issues?.call(rules) ?? const [];

  @override
  Future<int> count(SmartPlaylistRules rules) async {
    counted.add(rules);
    return rules.rules.length * 10;
  }

  @override
  Future<QueueLibraryDbPage> page(
    SmartPlaylistRules rules, {
    required int limit,
    QueueLibraryDbCursor? cursor,
  }) async => const QueueLibraryDbPage(rows: [], nextCursor: null);

  @override
  Future<List<SmartPlaylist>> playlists() async => saved;

  @override
  Future<SmartPlaylist> save(SmartPlaylist playlist) async {
    if (failSave) throw StateError('disk full');
    final kept = SmartPlaylist(
      id: playlist.id.isEmpty ? 'kept-${saved.length + 1}' : playlist.id,
      name: playlist.name,
      rules: playlist.rules,
    );
    saved.add(kept);
    return kept;
  }

  @override
  Future<void> delete(String id) async {}
}

class _Settings extends SettingsNotifier {
  @override
  AppSettings build() => const AppSettings();
}

class _Collections extends LibraryCollectionsNotifier {
  @override
  LibraryCollectionsState build() => LibraryCollectionsState(isLoaded: true);
}

const _rock = SmartRule(
  field: SmartRuleFields.genre,
  operator: SmartRuleOperators.isValue,
  values: ['Rock'],
);
const _nineties = SmartRule(
  field: SmartRuleFields.year,
  operator: SmartRuleOperators.between,
  values: ['1990', '1999'],
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));
  setUpAll(() async {
    await (FontLoader('packages/cupertino_icons/CupertinoIcons')..addFont(
          rootBundle.load('packages/cupertino_icons/assets/CupertinoIcons.ttf'),
        ))
        .load();
  });

  Widget app(_Backend? backend, Widget home, {bool mornye = false}) =>
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(_Settings.new),
          libraryCollectionsProvider.overrideWith(_Collections.new),
          smartPlaylistBackendProvider.overrideWithValue(backend),
        ],
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.light) : ThemeData(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: home,
        ),
      );

  /// A page with one button that opens the editor and keeps what it saved.
  Future<List<SmartPlaylist?>> openEditor(
    WidgetTester tester,
    _Backend backend, {
    SmartPlaylist? playlist,
    bool mornye = false,
  }) async {
    final results = <SmartPlaylist?>[];
    await tester.pumpWidget(
      app(
        backend,
        mornye: mornye,
        Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => results.add(
                await openSmartPlaylistEditor(context, playlist: playlist),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    return results;
  }

  /// Scrolls [finder] into view, taps it and lets the page come to rest.
  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> tapChip(WidgetTester tester, String label) =>
      tapVisible(tester, find.widgetWithText(AppChoiceChip, label));

  Future<void> addRule(WidgetTester tester) =>
      tapVisible(tester, find.byKey(const ValueKey('smart-rule-add')));

  Future<void> done(WidgetTester tester) =>
      tapVisible(tester, find.text('Done'));

  /// The rule sheet's value field: the first, or the end of a range.
  Finder valueField({bool to = false}) => find.descendant(
    of: find.byKey(ValueKey(to ? 'smart-rule-value-to' : 'smart-rule-value')),
    matching: find.byType(EditableText),
  );

  test('rules survive a round trip and compare by value', () {
    const rules = SmartPlaylistRules(
      match: SmartRuleMatch.any,
      rules: [_rock, _nineties],
    );
    final copy = SmartPlaylistRules.fromJson(rules.toJson());
    expect(copy, rules);
    expect(copy.hashCode, rules.hashCode);
    expect(copy, isNot(const SmartPlaylistRules(rules: [_rock, _nineties])));
    expect(
      SmartPlaylistRules.fromJson(const {'rules': 'broken'}),
      const SmartPlaylistRules(),
    );
  });

  testWidgets('fields and conditions without a label are left out', (
    tester,
  ) async {
    late AppLocalizations l10n;
    await tester.pumpWidget(
      app(
        null,
        Builder(
          builder: (context) {
            l10n = context.l10n;
            return const SizedBox();
          },
        ),
      ),
    );
    final fields = editableSmartRuleFields(l10n, _fields);
    expect(fields.map((field) => field.id), [
      SmartRuleFields.genre,
      SmartRuleFields.year,
      SmartRuleFields.loved,
      SmartRuleFields.dateAdded,
      SmartRuleFields.lastPlayed,
    ]);
    expect(fields.first.operators.map((op) => op.id), [
      SmartRuleOperators.isValue,
      SmartRuleOperators.contains,
    ]);
    expect(fields.first.suggestions, ['Rock', 'Jazz', 'Ambient']);
    // A condition that takes another number of values than the editor
    // can enter is not offered either.
    expect(
      editableSmartRuleFields(l10n, const [
        SmartRuleField(SmartRuleFields.year, [
          SmartRuleOperator(SmartRuleOperators.between, SmartRuleInput.year),
        ]),
      ]),
      isEmpty,
    );

    expect(smartRuleSentence(l10n, _rock), 'Genre is Rock');
    expect(smartRuleSentence(l10n, _nineties), 'Year from 1990 to 1999');
    expect(
      smartRuleSentence(
        l10n,
        const SmartRule(
          field: SmartRuleFields.dateAdded,
          operator: SmartRuleOperators.inLast,
          values: ['30'],
        ),
      ),
      'Date added in the last 30 days',
    );
    expect(
      smartRuleSentence(
        l10n,
        const SmartRule(
          field: SmartRuleFields.loved,
          operator: SmartRuleOperators.isTrue,
        ),
      ),
      'Loved: yes',
    );
    expect(
      smartRuleSentence(
        l10n,
        const SmartRule(
          field: SmartRuleFields.lastPlayed,
          operator: SmartRuleOperators.never,
        ),
      ),
      'Last played: never',
    );
  });

  for (final mornye in [false, true]) {
    testWidgets('rules are added, counted and saved (Mornye: $mornye)', (
      tester,
    ) async {
      final backend = _Backend();
      final results = await openEditor(tester, backend, mornye: mornye);

      expect(find.text('New smart playlist'), findsOneWidget);
      expect(find.text('Add a rule to choose the songs'), findsOneWidget);
      expect(find.text('All rules'), findsNothing);

      await addRule(tester);
      expect(find.widgetWithText(AppChoiceChip, 'Genre'), findsOneWidget);
      expect(find.widgetWithText(AppChoiceChip, 'Last played'), findsOneWidget);
      expect(find.text('mood'), findsNothing);
      expect(find.text('sounds_like'), findsNothing);
      // Nothing to add until the rule has a value.
      await done(tester);
      expect(find.widgetWithText(AppChoiceChip, 'Genre'), findsOneWidget);
      await tapChip(tester, 'Rock');
      await done(tester);

      expect(find.text('Genre is Rock'), findsOneWidget);
      expect(find.text('10 songs match'), findsOneWidget);
      expect(find.text('All rules'), findsNothing);

      await addRule(tester);
      await tapChip(tester, 'Year');
      await tapChip(tester, 'between');
      await tester.enterText(valueField(), '1999');
      await tester.enterText(valueField(to: true), '1990');
      await tester.pumpAndSettle();
      expect(
        find.text('The first value must come before the second'),
        findsOneWidget,
      );
      await done(tester);
      expect(find.widgetWithText(AppChoiceChip, 'between'), findsOneWidget);
      await tester.enterText(valueField(), '1990');
      await tester.enterText(valueField(to: true), '1999');
      await tester.pumpAndSettle();
      await done(tester);

      expect(find.text('Year from 1990 to 1999'), findsOneWidget);
      expect(find.text('20 songs match'), findsOneWidget);
      expect(backend.counted.last.match, SmartRuleMatch.all);

      await tapVisible(tester, find.text('Any rule').hitTestable().first);
      expect(backend.counted.last.match, SmartRuleMatch.any);

      // No name, nothing to save.
      final create = find.text('Create');
      await tapVisible(tester, create);
      expect(backend.saved, isEmpty);

      await tester.enterText(
        find.byKey(const ValueKey('smart-playlist-name')),
        ' Nineties rock ',
      );
      await tester.pumpAndSettle();
      await tapVisible(tester, create);

      expect(backend.saved.single.name, 'Nineties rock');
      expect(
        backend.saved.single.rules,
        const SmartPlaylistRules(
          match: SmartRuleMatch.any,
          rules: [_rock, _nineties],
        ),
      );
      expect(results.single?.id, 'kept-1');
      expect(find.text('New smart playlist'), findsNothing);
      expect(find.text('Saved Nineties rock'), findsOneWidget);
    });
  }

  testWidgets('Mornye on a computer edits a rule in a form', (tester) async {
    debugDesktopPlatformOverride = true;
    addTearDown(() => debugDesktopPlatformOverride = null);
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    Future<void> choose(String popUp, String label) async {
      await tester.tap(
        find.byWidgetPredicate(
          (widget) =>
              widget is SettingsFormPopUp && widget.semanticLabel == popUp,
        ),
      );
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }

    final backend = _Backend();
    await openEditor(tester, backend, mornye: true);
    await addRule(tester);
    expect(find.byKey(const ValueKey('smart-rule-desktop')), findsOneWidget);
    expect(find.byType(AppChoiceChip), findsNothing);

    await choose('Field', 'Last played');
    await choose('Condition', 'in the last');
    await tester.tap(find.widgetWithText(DesktopPushButton, '90 days'));
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(valueField()).controller.text, '90');
    await done(tester);
    expect(find.text('Last played in the last 90 days'), findsOneWidget);
    expect(find.text('10 songs match'), findsOneWidget);
  });

  testWidgets('a Material phone boxes the rule choices under quiet labels', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SmartRule? rule;
    await tester.pumpWidget(
      app(
        null,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async =>
                  rule = await showSmartRuleSheet(context, fields: _fields),
              child: const Text('Rule'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Rule'));
    await tester.pumpAndSettle();
    // The neutral chips need a group's fill to show on the sheet.
    for (final chip in ['Genre', 'contains', 'Jazz']) {
      expect(
        find.ancestor(
          of: find.widgetWithText(AppChoiceChip, chip),
          matching: find.byType(SettingsGroup),
        ),
        findsOneWidget,
      );
    }
    await tester.tap(find.widgetWithText(AppChoiceChip, 'Jazz'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(rule?.field, SmartRuleFields.genre);
    expect(tester.takeException(), isNull);
  });

  testWidgets('days come from a quick choice or the field', (tester) async {
    final backend = _Backend();
    await openEditor(tester, backend);
    await addRule(tester);
    await tapChip(tester, 'Date added');
    expect(find.widgetWithText(AppChoiceChip, 'in the last'), findsOneWidget);
    await tapChip(tester, '30 days');
    await done(tester);
    expect(find.text('Date added in the last 30 days'), findsOneWidget);

    await addRule(tester);
    await tapChip(tester, 'Loved');
    // A yes or no condition takes no value.
    expect(valueField(), findsNothing);
    await tapChip(tester, 'no');
    await done(tester);
    expect(find.text('Loved: no'), findsOneWidget);
  });

  testWidgets('a saved playlist opens with its rules and can lose one', (
    tester,
  ) async {
    final backend = _Backend();
    final results = await openEditor(
      tester,
      backend,
      playlist: const SmartPlaylist(
        id: 'kept-7',
        name: 'Rock years',
        rules: SmartPlaylistRules(rules: [_rock, _nineties]),
      ),
    );
    expect(find.text('Edit smart playlist'), findsOneWidget);
    expect(find.text('Rock years'), findsOneWidget);
    expect(find.text('Genre is Rock'), findsOneWidget);
    expect(find.text('20 songs match'), findsOneWidget);
    expect(find.text('All rules'), findsWidgets);

    // A tap on a rule opens it with its own values.
    await tapVisible(tester, find.text('Year from 1990 to 1999'));
    expect(tester.widget<EditableText>(valueField()).controller.text, '1990');
    expect(
      tester.widget<EditableText>(valueField(to: true)).controller.text,
      '1999',
    );
    await tester.enterText(valueField(), '1980');
    await tester.pumpAndSettle();
    await done(tester);
    expect(find.text('Year from 1980 to 1999'), findsOneWidget);

    await tapVisible(tester, findByTooltip('Remove rule').first);
    expect(find.text('Genre is Rock'), findsNothing);
    expect(find.text('10 songs match'), findsOneWidget);
    expect(find.text('All rules'), findsNothing);

    final save = find.text('Save');
    await tapVisible(tester, save);
    expect(results.single?.id, 'kept-7');
    expect(backend.saved.single.rules.rules, [
      const SmartRule(
        field: SmartRuleFields.year,
        operator: SmartRuleOperators.between,
        values: ['1980', '1999'],
      ),
    ]);
  });

  testWidgets('a rule the Library turns down is marked and blocks saving', (
    tester,
  ) async {
    final backend = _Backend()
      ..issues = (rules) => [
        for (final (index, rule) in rules.rules.indexed)
          if (rule.field == SmartRuleFields.year)
            SmartRuleIssue(index, SmartRuleIssue.valueInvalid),
      ];
    final results = await openEditor(
      tester,
      backend,
      playlist: const SmartPlaylist(
        id: 'kept-7',
        name: 'Rock years',
        rules: SmartPlaylistRules(rules: [_rock, _nineties]),
      ),
    );
    expect(find.text("This value can't be used"), findsOneWidget);
    expect(
      find.text('Fix the marked rules to see what matches'),
      findsOneWidget,
    );
    expect(backend.counted, isEmpty);

    // Change something so there is a reason to save.
    await tapVisible(tester, find.text('Any rule').hitTestable().first);
    expect(find.text("This value can't be used"), findsOneWidget);
    final save = find.text('Save');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    // Save is disabled while a rule is marked.
    await tester.tap(save, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(backend.saved, isEmpty);
    expect(results, isEmpty);

    // Without the rule the rest can be saved.
    await tapVisible(tester, findByTooltip('Remove rule').last);
    expect(find.text("This value can't be used"), findsNothing);
    expect(find.text('10 songs match'), findsOneWidget);
    await tapVisible(tester, save);
    expect(backend.saved.single.rules.rules, [_rock]);
  });

  testWidgets('a failed save keeps the editor open and says so', (
    tester,
  ) async {
    final backend = _Backend()..failSave = true;
    final results = await openEditor(
      tester,
      backend,
      playlist: const SmartPlaylist(
        name: 'Rock',
        rules: SmartPlaylistRules(rules: [_rock]),
      ),
    );
    final save = find.text('Save');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text("Couldn't save the smart playlist"), findsOneWidget);
    expect(find.text('Edit smart playlist'), findsOneWidget);
    expect(results, isEmpty);
  });

  testWidgets('leaving with changes asks first', (tester) async {
    final backend = _Backend();
    final results = await openEditor(tester, backend);
    await tester.enterText(
      find.byKey(const ValueKey('smart-playlist-name')),
      'Draft',
    );
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Discard Changes?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('New smart playlist'), findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('New smart playlist'), findsNothing);
    expect(results, [null]);
    expect(backend.saved, isEmpty);
  });

  testWidgets('Create playlist offers a smart playlist once rules can run', (
    tester,
  ) async {
    Widget home() => Consumer(
      builder: (context, ref, _) => Scaffold(
        body: TextButton(
          onPressed: () => showCreatePlaylistSheet(context, ref),
          child: const Text('Open'),
        ),
      ),
    );
    await tester.pumpWidget(app(null, home()));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    final rules = find.byKey(const ValueKey('new-playlist-rules'));
    expect(find.byKey(const ValueKey('new-playlist-empty')), findsOneWidget);
    expect(rules, findsNothing);

    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(_Backend(), home()));
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(rules);
    await tester.pumpAndSettle();
    expect(find.text('New smart playlist'), findsOneWidget);
    expect(find.byType(SettingsSegmentedChoice<SmartRuleMatch>), findsNothing);
  });
}
