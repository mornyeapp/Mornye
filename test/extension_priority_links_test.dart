import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/explore_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/download_fallback_extensions_page.dart';
import 'package:mornye/screens/settings/download_settings_page.dart';
import 'package:mornye/screens/settings/extensions_page.dart';
import 'package:mornye/screens/settings/metadata_provider_priority_page.dart';
import 'package:mornye/screens/settings/provider_priority_list_page.dart';
import 'package:mornye/screens/settings/provider_priority_page.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/priority_settings_scaffold.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_form_choice.dart';
import 'package:mornye/widgets/settings_group.dart';

import 'support/fixed_settings.dart';

class _Extensions extends ExtensionNotifier {
  _Extensions(this.extension);
  final Extension extension;

  @override
  ExtensionState build() =>
      ExtensionState(isInitialized: true, extensions: [extension]);

  void update([List<Extension>? extensions]) => state = state.copyWith(
    extensions: extensions,
    settingsRevisions: {extension.id: 1},
  );
}

class _Feed extends ExploreNotifier {
  final calls = <String>[];

  @override
  ExploreState build() => const ExploreState();

  @override
  void clear() => calls.add('clear');

  @override
  Future<void> refresh() async => calls.add('refresh');
}

void main() {
  const extension = Extension(
    id: 'example.music',
    name: 'example.music',
    displayName: 'Example Music',
    version: '1.0.0',
    description: 'Example provider',
    enabled: true,
    status: 'loaded',
    hasDownloadProvider: true,
    hasMetadataProvider: true,
  );
  final rows = [
    ('Download Priority', 'Set download service order', ProviderPriorityPage),
    (
      'Metadata Priority',
      'Set search & metadata source order',
      MetadataProviderPriorityPage,
    ),
    (
      'Fallback Extensions',
      'Choose which installed download extensions can be used as fallback',
      DownloadFallbackExtensionsPage,
    ),
  ];
  Future<ProviderContainer> pumpPickers(
    WidgetTester tester, {
    required bool mornye,
    required _Extensions extensions,
    _Feed? feed,
    AppSettings settings = const AppSettings(),
  }) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(540, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(() => FixedSettingsNotifier(settings)),
          extensionProvider.overrideWith(() => extensions),
          if (feed != null) exploreProvider.overrideWith(() => feed),
        ],
        child: MaterialApp(
          theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ExtensionsPage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return ProviderScope.containerOf(
      tester.element(find.byType(ExtensionsPage)),
    );
  }

  final searchable = extension.copyWith(
    searchBehavior: const SearchBehavior(enabled: true, primary: true),
  );

  testWidgets('unrelated updates keep both extension picker rows', (
    tester,
  ) async {
    final extensions = _Extensions(searchable);
    final container = await pumpPickers(
      tester,
      mornye: false,
      extensions: extensions,
    );
    SettingsItem row(String title) => tester.widget(
      find.byWidgetPredicate(
        (widget) => widget is SettingsItem && widget.title == title,
      ),
    );
    final search = {row('Search Provider')};
    final feed = {row('Search Feed Provider')};
    final other = extension.copyWith(id: 'example.other', displayName: 'Other');
    for (final update in <VoidCallback>[
      () => container.read(settingsProvider.notifier).setAutoFallback(false),
      () => extensions.update(),
      () => extensions.update([searchable, other]),
    ]) {
      update();
      await tester.pumpAndSettle();
      search.add(row('Search Provider'));
      feed.add(row('Search Feed Provider'));
    }
    expect((search.length, feed.length), (1, 1));
    // A second search choice does not change Auto, but must appear on tap.
    extensions.update([
      searchable,
      other.copyWith(
        searchBehavior: const SearchBehavior(
          enabled: true,
          placeholder: 'Find songs',
        ),
      ),
    ]);
    await tester.pumpAndSettle();
    expect(row('Search Provider'), same(search.single));
    await tester.tap(find.text('Search Provider'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Find songs'));
    await tester.pumpAndSettle();
    expect(container.read(settingsProvider).searchProvider, other.id);
    expect(row('Search Provider').subtitle, other.displayName);
    expect(row('Search Feed Provider'), same(feed.single));
    extensions.update([searchable.copyWith(enabled: false)]);
    await tester.pumpAndSettle();
    expect(row('Search Provider').onTap, isNull);
    expect(row('Search Feed Provider').onTap, isNotNull);
  });

  for (final mornye in [false, true]) {
    testWidgets('Search Provider keeps Auto selectable ($mornye)', (
      tester,
    ) async {
      final container = await pumpPickers(
        tester,
        mornye: mornye,
        extensions: _Extensions(searchable),
        settings: const AppSettings(searchProvider: 'example.music'),
      );
      await tester.tap(find.text('Search Provider'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Auto').hitTestable());
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).searchProvider, isNull);
      expect(find.text('Auto (Example Music)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
      'feed choices keep Auto, Off and the disabled empty row ($mornye)',
      (tester) async {
        final feed = _Feed();
        final extensions = _Extensions(extension);
        final container = await pumpPickers(
          tester,
          mornye: mornye,
          extensions: extensions,
          feed: feed,
        );
        Future<List<AppSheetOption>> open() async {
          await tester.tap(find.text('Search Feed Provider'));
          await tester.pumpAndSettle();
          return tester
              .widgetList<AppSheetOption>(find.byType(AppSheetOption))
              .toList();
        }

        final empty = await open();
        expect(empty, hasLength(3));
        expect(empty.last.enabled, isFalse);
        expect((empty.first.trailing as AppIcon).icon, Icons.check_circle);
        await tester.tap(find.byWidget(empty[1]));
        await tester.pumpAndSettle();
        expect(
          container.read(settingsProvider).homeFeedProvider,
          AppSettings.homeFeedProviderOff,
        );
        expect(feed.calls, ['clear']);
        extensions.update([
          extension.copyWith(capabilities: const {'homeFeed': true}),
        ]);
        await tester.pumpAndSettle();
        final enabled = await open();
        expect(enabled[1].selected, isTrue);
        await tester.tap(find.byWidget(enabled.last));
        await tester.pumpAndSettle();
        expect(container.read(settingsProvider).homeFeedProvider, extension.id);
        final chosen = await open();
        expect(chosen.last.selected, isTrue);
        await tester.tap(find.byWidget(chosen.first));
        await tester.pumpAndSettle();
        expect(container.read(settingsProvider).homeFeedProvider, isNull);
        expect(feed.calls, ['clear', 'refresh', 'refresh']);
      },
    );

    for (final (enabled, download, metadata) in [
      (true, true, true),
      (false, true, true),
      (true, false, true),
      (true, true, false),
    ]) {
      for (final (title, subtitle, destination) in rows) {
        testWidgets('$title ($mornye, $enabled, $download, $metadata)', (
          tester,
        ) async {
          final available =
              enabled &&
              (destination == MetadataProviderPriorityPage
                  ? metadata
                  : download);
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                settingsProvider.overrideWith(FixedSettingsNotifier.new),
                extensionProvider.overrideWith(
                  () => _Extensions(
                    extension.copyWith(
                      enabled: enabled,
                      hasDownloadProvider: download,
                      hasMetadataProvider: metadata,
                    ),
                  ),
                ),
              ],
              child: MaterialApp(
                theme: mornye
                    ? MornyeTheme.build(Brightness.dark)
                    : ThemeData(),
                localizationsDelegates: AppLocalizations.localizationsDelegates,
                supportedLocales: AppLocalizations.supportedLocales,
                home: SettingsSearchHighlightScope(
                  targetLabel: title,
                  child: const ExtensionsPage(),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final target = find.byWidgetPredicate(
            (widget) => widget is SettingsSearchTarget && widget.label == title,
          );
          expect(target, findsOneWidget);
          expect(
            find.byKey(ValueKey('settings-highlight:$title')),
            findsOneWidget,
          );
          expect(find.text(title).hitTestable(), findsOneWidget);
          expect(
            find.descendant(
              of: target,
              matching: find.text(
                available
                    ? subtitle
                    : 'No extensions with ${destination == MetadataProviderPriorityPage ? 'metadata' : 'download'} provider',
              ),
            ),
            findsOneWidget,
          );
          final settingsItem = find.ancestor(
            of: target,
            matching: find.byType(SettingsItem),
          );
          // Both styles use the standard row, so the link lines up with the
          // other rows of its group.
          expect(settingsItem, findsOneWidget);
          final opacity = find.ancestor(
            of: settingsItem,
            matching: find.byType(Opacity),
          );
          expect(
            tester.widget<Opacity>(opacity.first).opacity,
            available ? 1 : 0.5,
          );
          await tester.tap(find.text(title));
          await tester.pumpAndSettle();
          expect(
            find.byType(destination),
            available ? findsOneWidget : findsNothing,
          );
          expect(
            find.byType(ExtensionsPage),
            available ? findsNothing : findsOneWidget,
          );
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
        });
      }
    }

    for (final page in [ExtensionsPage, DownloadSettingsPage]) {
      testWidgets('Fallback Extensions says it needs Auto Fallback '
          '($mornye, $page)', (tester) async {
        // Material hides the row while Auto Fallback is off at every size;
        // a TV keeps the whole Download page with the note.
        final tv = !mornye && page == DownloadSettingsPage;
        debugAndroidTvOverride = tv ? true : null;
        addTearDown(() => debugAndroidTvOverride = null);
        tester.view.physicalSize = Size(tv ? 960 : 430, 2400);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(
                () => FixedSettingsNotifier(
                  const AppSettings(autoFallback: false),
                ),
              ),
              extensionProvider.overrideWith(() => _Extensions(extension)),
            ],
            child: MaterialApp(
              theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: page == ExtensionsPage
                  ? const ExtensionsPage()
                  : const DownloadSettingsPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Used only while Auto Fallback is on.'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('Primary Provider without a search extension keeps its width '
        'and a short choice ($mornye)', (tester) async {
      tester.view.physicalSize = const Size(430, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(FixedSettingsNotifier.new),
            extensionProvider.overrideWith(() => _Extensions(extension)),
          ],
          child: MaterialApp(
            theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            // A phone keeps both rows in the landing's Search Source group.
            home: const DownloadSettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Mornye has a row for each, Material a card with its chips.
      Finder part(String label) => mornye
          ? find.widgetWithText(SettingsItem, label)
          : find.byWidgetPredicate(
              (widget) =>
                  widget is SettingsSearchTarget && widget.label == label,
            );
      double width(String label) => tester.getSize(part(label)).width;
      expect(width('Primary Provider'), width('Default Search Tab'));
      if (!mornye) {
        // A Material phone titles both like the rows around them.
        final body = Theme.of(
          tester.element(find.byType(DownloadSettingsPage)),
        ).textTheme.bodyLarge!;
        for (final title in ['Primary Provider', 'Default Search Tab']) {
          final text = tester.widget<Text>(find.text(title));
          expect(text.style?.fontSize, body.fontSize);
          expect(text.style?.fontWeight, body.fontWeight);
        }
        expect(
          tester.getTopLeft(find.text('Primary Provider')).dx,
          tester.getTopLeft(find.text('Default Search Tab')).dx,
        );
      }
      // The reason has its own line, and Mornye says it in the choice's place.
      expect(find.text('Auto'), mornye ? findsNothing : findsOneWidget);
      expect(
        find.textContaining('No extensions with custom search'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final metadata in [true, false]) {
      testWidgets('metadata priority page words ($mornye, $metadata)', (
        tester,
      ) async {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              settingsProvider.overrideWith(FixedSettingsNotifier.new),
              extensionProvider.overrideWith(
                () => _Extensions(
                  extension.copyWith(hasMetadataProvider: metadata),
                ),
              ),
            ],
            child: MaterialApp(
              theme: mornye ? MornyeTheme.build(Brightness.dark) : ThemeData(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: const MetadataProviderPriorityPage(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.text('No extensions with metadata provider'),
          metadata ? findsNothing : findsOneWidget,
        );
        expect(
          find.text('Providers are asked in this order, from top to bottom.'),
          metadata ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Example Music'),
          metadata ? findsOneWidget : findsNothing,
        );
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final chosen in ['', 'example.music']) {
    testWidgets('the form picks the download service from a pop-up '
        '(${chosen.isEmpty ? 'unset' : 'set'})', (tester) async {
      tester.view.physicalSize = const Size(1200, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(
              () => FixedSettingsNotifier(AppSettings(defaultService: chosen)),
            ),
            extensionProvider.overrideWith(() => _Extensions(extension)),
          ],
          child: MaterialApp(
            theme: MornyeTheme.build(Brightness.dark),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: const MornyeSettingsForm(child: DownloadSettingsPage()),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final service = find.byWidgetPredicate(
        (widget) =>
            widget is SettingsFormPopUp && widget.semanticLabel == 'Service',
      );
      expect(service, findsOneWidget);
      expect(
        find.descendant(
          of: service,
          matching: find.text(chosen.isEmpty ? 'Not set' : 'Example Music'),
        ),
        findsOneWidget,
      );
      expect(find.byType(SettingsChoiceChip), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a priority order dragged back has nothing to save', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          extensionProvider.overrideWith(() => _Extensions(extension)),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: ProviderPriorityListPage(
            loadAllProviders: (_) => ['one', 'two'],
            currentPriority: (_) => ['one', 'two'],
            save: (_, _) async {},
            title: (_) => 'Order',
            description: (_) => 'Description',
            infoText: (_) => 'Info',
            emptyTitle: (_) => 'Empty',
            savedSnackbar: (_) => 'Saved',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    bool changed() => tester
        .widget<PrioritySettingsScaffold>(find.byType(PrioritySettingsScaffold))
        .hasChanges;
    void move(int from, int to) => tester
        .widget<SliverReorderableList>(find.byType(SliverReorderableList))
        .onReorderItem!(from, to);
    move(0, 1);
    await tester.pump();
    expect(changed(), isTrue);
    move(0, 1);
    await tester.pump();
    expect(changed(), isFalse);
  });

  testWidgets('an empty priority page is a note in the desktop form', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          extensionProvider.overrideWith(
            () => _Extensions(extension.copyWith(hasMetadataProvider: false)),
          ),
        ],
        child: MaterialApp(
          theme: MornyeTheme.build(Brightness.dark),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const MornyeSettingsForm(child: MetadataProviderPriorityPage()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.ancestor(
        of: find.text('No extensions with metadata provider'),
        matching: find.byType(SettingsInfoCard),
      ),
      findsOneWidget,
    );
    expect(find.byType(EmptyState), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
