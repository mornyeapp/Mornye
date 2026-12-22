import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/settings/download_fallback_extensions_page.dart';
import 'package:mornye/screens/settings/download_settings_page.dart';
import 'package:mornye/screens/settings/extensions_page.dart';
import 'package:mornye/screens/settings/metadata_provider_priority_page.dart';
import 'package:mornye/screens/settings/provider_priority_list_page.dart';
import 'package:mornye/screens/settings/provider_priority_page.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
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
  for (final mornye in [false, true]) {
    testWidgets('Search Provider keeps Auto selectable ($mornye)', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(540, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            settingsProvider.overrideWith(
              () => FixedSettingsNotifier(
                const AppSettings(searchProvider: 'example.music'),
              ),
            ),
            extensionProvider.overrideWith(
              () => _Extensions(
                extension.copyWith(
                  searchBehavior: const SearchBehavior(
                    enabled: true,
                    primary: true,
                  ),
                ),
              ),
            ),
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
      final container = ProviderScope.containerOf(
        tester.element(find.byType(ExtensionsPage)),
      );
      await tester.tap(find.text('Search Provider'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Auto').hitTestable());
      await tester.pumpAndSettle();
      expect(container.read(settingsProvider).searchProvider, isNull);
      expect(find.text('Auto (Example Music)'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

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
      SettingsSearchTarget target(String label) => tester.widget(
        find.byWidgetPredicate(
          (widget) => widget is SettingsSearchTarget && widget.label == label,
        ),
      );
      double width(String label) => tester
          .getSize(find.byWidget(target(label), skipOffstage: false))
          .width;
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
      // The reason has its own line; the choice is not cut off.
      expect(find.text('Auto'), findsOneWidget);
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
