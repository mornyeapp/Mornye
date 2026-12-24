import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/screens/repo/extension_details_screen.dart';
import 'package:mornye/screens/repo/repositories_screen.dart';
import 'package:mornye/screens/repo_tab.dart';
import 'package:mornye/theme/app_theme.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart'
    show DesktopGlyphButton;
import 'package:mornye/widgets/desktop/desktop_plain_row.dart';
import 'package:mornye/widgets/extension_repo_card.dart';
import 'package:mornye/widgets/extension_row.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart';
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:mornye/widgets/settings_group.dart';

import 'support/pump_frames.dart';
import 'support/tooltip_finder.dart';

const _first = 'https://example.com/registry.json';
const _second =
    'https://raw.githubusercontent.com/example/repo/main/registry.json';
const _third = 'https://example.com/third/registry.json';

RepoExtension _entry(String url, String name, String version) => RepoExtension(
  id: 'ext-a',
  name: 'ext-a',
  displayName: 'Example extension',
  version: version,
  description: 'An example',
  category: RepoCategory.utility,
  updatedAt: '',
  isInstalled: true,
  installedVersion: '1.0.0',
  registryUrl: url,
  registryName: name,
);

final _sources = [
  _entry(_first, 'Example One', '1.0.0'),
  _entry(_second, 'example/repo', '2.0.0'),
];

class _Repo extends RepoNotifier {
  _Repo({
    this.urls = const [_first, _second],
    this.missing = false,
    this.loading = false,
    this.removes = true,
  });

  final List<String> urls;
  final bool missing;

  /// Starts with no extensions yet, until [finishLoading].
  final bool loading;
  final bool removes;
  final removed = <String>[];
  final added = <String>[];

  /// What the next added repository fails with.
  String? _addError;
  final moved = <(String, String)>[];

  void finishLoading() => state = _loaded().copyWith(isLoading: false);

  @override
  RepoState build() => loading
      ? RepoState(isInitialized: true, isLoading: true, registryUrls: urls)
      : _loaded();

  RepoState _loaded() => RepoState(
    isInitialized: true,
    registryUrls: urls,
    sources: [
      if (urls.contains(_first))
        const RepoSource(
          registryUrl: _first,
          name: 'Example One',
          extensionCount: 3,
        ),
      if (urls.contains(_second))
        const RepoSource(
          registryUrl: _second,
          name: 'example/repo',
          error: 'Registry could not be reached',
        ),
    ],
    extensions: [
      missing
          ? _sources.first.copyWith(
              registryUrl: _third,
              registryName: 'Example Three',
              sourceMissing: true,
              sources: _sources,
            )
          : _sources.first.copyWith(sources: _sources),
    ],
  );

  @override
  Future<void> initialize(String cacheDir) async {}

  @override
  Future<void> refresh({bool forceRefresh = false}) async {}

  @override
  Future<bool> removeRegistryUrl(String url) async {
    if (!removes) {
      state = state.copyWith(error: 'Disk is full');
      return false;
    }
    removed.add(url);
    state = state.copyWith(
      registryUrls: [
        for (final u in state.registryUrls)
          if (u != url) u,
      ],
    );
    return true;
  }

  @override
  Future<RepoAddResult> addRegistryUrl(String url) async {
    if (state.registryUrls.contains(url)) {
      return RepoAddResult(RepoAddStatus.duplicate, registryUrl: url);
    }
    if (_addError != null) {
      return RepoAddResult(RepoAddStatus.failed, error: _addError);
    }
    if (!url.startsWith('https://')) {
      return RepoAddResult(
        RepoAddStatus.failed,
        error: 'registry URL is invalid: $url',
      );
    }
    added.add(url);
    state = state.copyWith(registryUrls: [...state.registryUrls, url]);
    return RepoAddResult(RepoAddStatus.added, registryUrl: url);
  }

  @override
  Future<void> changeExtensionSource(String id, String url) async {
    moved.add((id, url));
  }
}

class _RemovingExtensions extends ExtensionNotifier {
  _RemovingExtensions({required this.succeeds});

  final bool succeeds;
  final removed = <String>[];

  @override
  ExtensionState build() => const ExtensionState(isInitialized: true);

  @override
  Future<bool> removeExtension(String extensionId) async {
    removed.add(extensionId);
    if (!succeeds) state = state.copyWith(error: 'Package is locked');
    return succeeds;
  }
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 800));
}

void main() {
  for (final mornye in [false, true]) {
    final style = mornye ? 'Mornye' : 'Material';

    Widget app(_Repo repo, Widget home) => ProviderScope(
      overrides: [repoProvider.overrideWith(() => repo)],
      child: MaterialApp(
        theme: mornye ? MornyeTheme.build(Brightness.light) : AppTheme.light(),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: home,
      ),
    );

    testWidgets('$style repositories list, remove with confirmation', (
      tester,
    ) async {
      final repo = _Repo();
      await tester.pumpWidget(app(repo, const RepositoriesScreen()));
      await _settle(tester);

      expect(find.text('Example One'), findsOneWidget);
      expect(find.text(_first), findsOneWidget);
      expect(find.text('3 extensions'), findsOneWidget);
      expect(find.text('example/repo'), findsOneWidget);
      expect(find.text('Registry could not be reached'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('repository-$_second')),
          matching: findByTooltip('Remove repository'),
        ),
      );
      await _settle(tester);
      expect(find.textContaining('example/repo and its extensions'), findsOne);
      await tester.tap(find.text('Remove'));
      await _settle(tester);
      expect(repo.removed, [_second]);
      expect(find.byKey(const ValueKey('repository-$_second')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('$style repository that cannot be removed says why', (
      tester,
    ) async {
      final repo = _Repo(removes: false);
      await tester.pumpWidget(app(repo, const RepositoriesScreen()));
      await _settle(tester);
      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('repository-$_second')),
          matching: findByTooltip('Remove repository'),
        ),
      );
      await _settle(tester);
      await tester.tap(find.text('Remove'));
      await _settle(tester);
      expect(find.textContaining("Couldn't remove example/repo"), findsOne);
      expect(find.byKey(const ValueKey('repository-$_second')), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('$style repositories on a computer are plain rows only in '
        'Mornye', (tester) async {
      debugDesktopPlatformOverride = true;
      tester.view.physicalSize = const Size(1100, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        debugDesktopPlatformOverride = null;
        tester.view.reset();
      });
      final repo = _Repo();
      await tester.pumpWidget(app(repo, const RepositoriesScreen()));
      await _settle(tester);

      if (!mornye) {
        expect(find.byType(DesktopPlainRow), findsNothing);
        expect(find.byType(SettingsGroup), findsWidgets);
        await tester.pumpWidget(const SizedBox.shrink());
        return;
      }
      expect(find.byType(SettingsGroup), findsNothing);
      expect(find.byType(DesktopPlainRow), findsNWidgets(2));
      expect(tester.getRect(find.byType(DesktopPlainRow).first).left, 25);
      // The link and the count share the gray line; a failure has its own.
      expect(find.text('$_first · 3 extensions'), findsOneWidget);
      expect(find.text('Registry could not be reached'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byKey(const ValueKey('repository-$_second')),
          matching: find.byType(DesktopGlyphButton),
        ),
      );
      await _settle(tester);
      await tester.tap(find.text('Remove'));
      await _settle(tester);
      expect(repo.removed, [_second]);

      // Add sits in the toolbar and opens the same form.
      await tester.tap(find.byKey(const ValueKey('repository-add')));
      await _settle(tester);
      expect(
        find.byKey(const ValueKey('repository-url-field')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      '$style add repository rejects a duplicate and adds a new one',
      (tester) async {
        final repo = _Repo();
        await tester.pumpWidget(app(repo, const RepositoriesScreen()));
        await _settle(tester);

        Future<void> submit(String url) async {
          await tester.enterText(
            find.descendant(
              of: find.byKey(const ValueKey('repository-url-field')),
              matching: find.byType(EditableText),
            ),
            url,
          );
          await tester.tap(
            find.descendant(
              of: find.byType(Dialog),
              matching: find.text('Add Repository'),
            ),
          );
          await _settle(tester);
        }

        await tester.tap(find.byKey(const ValueKey('repository-add')));
        await _settle(tester);
        await submit('');
        expect(find.text('Enter the repository address first'), findsOneWidget);
        await submit('example');
        expect(
          find.textContaining('This is not a repository address'),
          findsOneWidget,
        );
        expect(find.textContaining('registry URL'), findsNothing);
        expect(repo.added, isEmpty);

        await submit(_first);
        expect(find.text('This repository is already added'), findsOneWidget);
        expect(repo.added, isEmpty);

        // Editing the address answers the error, which leaves at once.
        await tester.enterText(
          find.descendant(
            of: find.byKey(const ValueKey('repository-url-field')),
            matching: find.byType(EditableText),
          ),
          _third,
        );
        await tester.pump();
        expect(find.text('This repository is already added'), findsNothing);

        await submit(_third);
        expect(repo.added, [_third]);
        expect(find.byType(Dialog), findsNothing);
        expect(
          find.byKey(const ValueKey('repository-$_third')),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('$style store page moves an installed extension to another '
        'repository', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = _Repo();
      await tester.pumpWidget(
        app(repo, ExtensionDetailsScreen(extension: _sources.first)),
      );
      await _settle(tester);

      final row = find.byKey(const ValueKey('store-extension-repository'));
      expect(
        find.descendant(of: row, matching: find.text('Example One')),
        findsOneWidget,
      );
      await tester.tap(row);
      await pumpFrames(tester);
      expect(find.text('Change repository'), findsOneWidget);
      expect(find.text('v2.0.0'), findsOneWidget);
      await tester.tap(find.text('example/repo').last);
      await _settle(tester);
      expect(repo.moved, [('ext-a', _second)]);
      expect(
        find.text('Example extension now updates from example/repo'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final succeeds in [true, false]) {
      testWidgets('$style store page uninstall '
          '${succeeds ? 'says so and closes' : 'failure stays open'}', (
        tester,
      ) async {
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final extensions = _RemovingExtensions(succeeds: succeeds);
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              repoProvider.overrideWith(_Repo.new),
              extensionProvider.overrideWith(() => extensions),
            ],
            child: MaterialApp(
              theme: mornye
                  ? MornyeTheme.build(Brightness.light)
                  : AppTheme.light(),
              localizationsDelegates: AppLocalizations.localizationsDelegates,
              supportedLocales: AppLocalizations.supportedLocales,
              home: Builder(
                builder: (context) => Scaffold(
                  body: TextButton(
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            ExtensionDetailsScreen(extension: _sources.first),
                      ),
                    ),
                    child: const Text('Open store page'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open store page'));
        await _settle(tester);
        await tester.tap(findByTooltip('Uninstall'));
        await _settle(tester);
        await tester.tap(find.text('Uninstall').last);
        await _settle(tester);
        expect(extensions.removed, ['ext-a']);
        if (succeeds) {
          expect(find.text('Example extension removed'), findsOneWidget);
          expect(find.byType(ExtensionDetailsScreen), findsNothing);
        } else {
          expect(
            find.text("Couldn't remove Example extension: Package is locked"),
            findsOneWidget,
          );
          expect(find.byType(ExtensionDetailsScreen), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('$style store page explains a repository that dropped the '
        'extension', (tester) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final repo = _Repo(missing: true);
      await tester.pumpWidget(
        app(repo, ExtensionDetailsScreen(extension: _sources.first)),
      );
      await _settle(tester);
      expect(
        find.byKey(const ValueKey('store-source-missing')),
        findsOneWidget,
      );
      final row = find.byKey(const ValueKey('store-extension-repository'));
      expect(
        find.descendant(of: row, matching: find.text('Example Three')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('$style store page says an extension needs a newer app', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(800, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      Future<void> open(String? minAppVersion) async {
        await tester.pumpWidget(
          app(
            _Repo(),
            ExtensionDetailsScreen(
              extension: RepoExtension(
                id: 'example-provider',
                name: 'example-provider',
                displayName: 'Example provider',
                version: '1.0.0',
                description: 'An example',
                category: RepoCategory.metadata,
                updatedAt: '',
                minAppVersion: minAppVersion,
              ),
            ),
          ),
        );
        await _settle(tester);
      }

      await open('999.0.0');
      final notice = find.byKey(const ValueKey('store-requires-newer-app'));
      expect(notice, findsOneWidget);
      Finder said(String text) =>
          find.descendant(of: notice, matching: find.text(text));
      if (mornye) {
        expect(
          said(
            'This version needs app version 999.0.0 or newer. '
            'Update the app first.',
          ),
          findsOneWidget,
        );
      } else {
        // A Material tablet says it as a failure row: a title, then what to do.
        expect(
          said('This version needs app version 999.0.0 or newer'),
          findsOneWidget,
        );
        expect(said('Update the app first.'), findsOneWidget);
        expect(
          tester.getRect(said('Update the app first.')).top,
          greaterThan(
            tester
                .getRect(
                  said('This version needs app version 999.0.0 or newer'),
                )
                .bottom,
          ),
        );
        // The row keeps the info card's edges, as the red card did.
        final card = find.byType(ExtensionRepoCard).first;
        final cardBox = tester
            .widget<ExtensionRepoCard>(card)
            .margin
            .resolve(TextDirection.ltr)
            .deflateRect(tester.getRect(card));
        final row = tester.getRect(
          find
              .descendant(of: notice, matching: find.byType(DecoratedBox))
              .first,
        );
        expect(row.left, cardBox.left);
        expect(row.right, cardBox.right);
      }
      await open('1.0.0');
      expect(
        find.byKey(const ValueKey('store-requires-newer-app')),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('$style first repository form says why nothing was added', (
      tester,
    ) async {
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        paths,
        (_) async => '/tmp/mornye-repo-test',
      );
      addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
      final repo = _Repo(urls: const []);
      await tester.pumpWidget(app(repo, const RepoTab()));
      await _settle(tester);

      await tester.tap(find.text('Add Repository'));
      await _settle(tester);
      expect(find.text('Enter the repository address first'), findsOneWidget);

      // Typing an address answers the error, which leaves at once.
      await tester.enterText(find.byType(EditableText), 'example');
      await tester.pump();
      expect(find.text('Enter the repository address first'), findsNothing);
      await tester.tap(find.text('Add Repository'));
      await _settle(tester);
      expect(
        find.textContaining('This is not a repository address'),
        findsOneWidget,
      );
      expect(repo.added, isEmpty);

      // Without a keyring the way out is a switch on another page.
      repo._addError =
          'PlatformException(Libsecret error, secret_password_lookupv_sync: '
          'user interaction failed, null, null)';
      await tester.enterText(find.byType(EditableText), _first);
      await tester.tap(find.text('Add Repository'));
      await _settle(tester);
      expect(
        find.textContaining(
          'turn on "Use unsecured extension storage" in Settings > Extensions',
        ),
        findsOneWidget,
      );
      expect(find.textContaining('secret_password'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });

    for (final urls in [
      [_first, _second],
      [_first],
    ]) {
      testWidgets('$style store rows name the repository only with several '
          '(${urls.length})', (tester) async {
        const paths = MethodChannel('plugins.flutter.io/path_provider');
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          paths,
          (_) async => '/tmp/mornye-repo-test',
        );
        addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
        final repo = _Repo(urls: urls);
        await tester.pumpWidget(app(repo, const RepoTab()));
        await _settle(tester);
        expect(find.text('Example extension'), findsOneWidget);
        expect(
          find.text('Example One'),
          urls.length > 1 ? findsOne : findsNothing,
        );
        // The row says its version and that it is installed in both
        // styles; Mornye lists it on the page, with no card or outline.
        final row = find.ancestor(
          of: find.text('Example extension'),
          matching: find.byType(ExtensionRow),
        );
        expect(
          find.descendant(of: row, matching: find.text('v1.0.0')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: row, matching: find.text('Installed')),
          findsOneWidget,
        );
        if (mornye) {
          expect(find.byType(ExtensionRepoCard), findsNothing);
          expect(find.byType(OutlinedButton), findsNothing);
        }
        // Mornye ends the title's line with the profile, as on every tab,
        // and the repositories button sits before it.
        final profile = find.byType(HomeProfileButton);
        expect(profile, mornye ? findsOneWidget : findsNothing);
        if (mornye) {
          final repositories = findByTooltip('Repositories');
          expect(repositories, findsOneWidget);
          expect(
            tester.getCenter(repositories).dx,
            lessThan(tester.getTopLeft(profile).dx),
          );
        }
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }

    testWidgets('$style store page ${mornye ? 'swaps' : 'fades'} its list '
        'in over the skeleton', (tester) async {
      const paths = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        paths,
        (_) async => '/tmp/mornye-repo-test',
      );
      addTearDown(() => messenger.setMockMethodCallHandler(paths, null));
      final repo = _Repo(loading: true);
      await tester.pumpWidget(app(repo, const RepoTab()));
      await tester.pump();
      expect(find.text('Example extension'), findsNothing);

      repo.finishLoading();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('Example extension'), findsOneWidget);
      final fade = find.byType(LoadedSliverFadeIn);
      if (mornye) {
        expect(fade, findsNothing);
      } else {
        final opacity = tester
            .widget<SliverFadeTransition>(
              find.ancestor(
                of: find.text('Example extension'),
                matching: find.byType(SliverFadeTransition),
              ),
            )
            .opacity;
        expect(opacity.value, inExclusiveRange(0, 1));
        // A slow first frame counts as a short one, so one long pump is not
        // enough.
        for (var i = 0; i < 10; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(opacity.value, 1);
      }
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
