import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/screens/repo/shelf/shelf_ability.dart';
import 'package:mornye/screens/repo/shelf/shelf_extension_page.dart';
import 'package:mornye/screens/repo/shelf/shelf_list.dart';
import 'package:mornye/screens/repo/shelf/shelf_page.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/widgets/connected_tabs.dart';

import '../test/support/fixed_settings.dart';
import '../test/support/shelf_fixture.dart';
import 'performance_probe.dart';

/// Changes of category while rows are still moving, then the first and
/// subsequent visits to a detail page. No repository requests or real installs.
void main() {
  final binding = PerformanceTestBinding.ensureInitialized();
  testWidgets('filter and open a collection of extensions', (tester) async {
    final probe = PerformanceProbe(binding, tester, suite: 'extensions');
    const channel = MethodChannel('com.zarz.mornye/backend');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'getExtensionSettings' ? '{}' : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final offers = [
      ...shelfOffers,
      for (int i = 0; i < 90; i++)
        shelfOffer('Sample $i', [i.isEven ? 'lyrics' : 'download']),
    ];
    final store = ShelfRepo(
      RepoState(
        isInitialized: true,
        registryUrls: const [shelfRegistry],
        sources: [
          RepoSource(
            registryUrl: shelfRegistry,
            name: 'Example Repository',
            extensionCount: offers.length,
          ),
        ],
        extensions: offers,
      ),
    );
    final installed = ShelfInstalled(
      ExtensionState(isInitialized: true, extensions: shelfCopies),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          settingsProvider.overrideWith(FixedSettingsNotifier.new),
          repoProvider.overrideWith(() => store),
          extensionProvider.overrideWith(() => installed),
        ],
        child: MaterialApp(
          theme: AppTheme.dark(),
          locale: const Locale('en'),
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: const ShelfPage(),
        ),
      ),
    );
    Future<void> frames(int count) async {
      for (var i = 0; i < count; i++) {
        await binding.endOfFrame;
      }
    }

    await probe.wait(const Duration(milliseconds: 1200));
    Offset tab(String text) => tester.getCenter(
      find
          .descendant(
            of: find.byType(ConnectedTabs<(ExtensionAbility?,)>),
            matching: find.text(text),
          )
          .hitTestable()
          .first,
    );
    final lyrics = tab('Lyrics');
    final all = tab('All');
    ShelfList list() => tester.widget<ShelfList>(find.byType(ShelfList));
    await probe.measure(
      'reverse_filter',
      () async {
        await frames(1);
        for (final hold in [8, 14]) {
          await tester.tapAt(lyrics);
          await frames(hold);
          expect(list().ability, ExtensionAbility.lyrics);
          await tester.tapAt(all);
          await frames(hold + 4);
          expect(list().ability, isNull);
        }
      },
      warmup: () async {},
      continuous: true,
    );

    final details = find.byType(ShelfExtensionPage);
    final row = tester.getCenter(find.text('North Songs').hitTestable());
    await probe.measure(
      'open_and_return',
      () async {
        await frames(1);
        await tester.tapAt(row);
        await frames(48);
        Navigator.of(tester.element(details)).pop();
        await frames(38);
      },
      beforeRun: () async => expect(details, findsNothing),
      warmup: () async {},
      continuous: true,
    );
    expect(details, findsNothing);
    expect(store.installed, isEmpty);
    expect(installed.switched, isEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await probe.finish();
  });
}
