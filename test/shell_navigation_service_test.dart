import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/widgets/view_queue_snackbar_action.dart';

/// A phone's destinations without Radio: Search is third, or fourth after
/// the Store.
List<ShellTab> _order({bool showRepo = false}) =>
    shellTabOrder(showRadio: false, showStore: showRepo, settingsTab: false);

void main() {
  testWidgets('a search asked for at launch waits for the shell', (
    tester,
  ) async {
    ShellNavigationService.requestSearch(identify: true, atLaunch: true);
    expect(ShellNavigationService.hasPendingSearchQuery, isFalse);
    final owner = Object();
    ShellNavigationService.registerTabSelectionHandler(
      owner: owner,
      handler: (_) =>
          ShellNavigationService.syncState(currentTabIndex: 2, tabs: _order()),
    );
    addTearDown(
      () => ShellNavigationService.unregisterTabSelectionHandler(owner),
    );
    await tester.pump();
    await tester.pump();
    expect(ShellNavigationService.hasPendingSearchQuery, isTrue);
    expect(ShellNavigationService.takePendingIdentify(), isTrue);
    expect(ShellNavigationService.takePendingIdentify(), isFalse);
    expect(ShellNavigationService.takePendingSearchQuery(), isNull);
  });

  for (final showRepo in [false, true]) {
    testWidgets('first search request reaches the lazy page (repo=$showRepo)', (
      tester,
    ) async {
      await tester.pumpWidget(
        MaterialApp(home: _SearchShell(showRepo: showRepo)),
      );
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNothing);

      await tester.tap(find.text('Search'));
      await tester.pumpAndSettle();
      final field = tester.widget<TextField>(find.byType(TextField));
      expect(field.focusNode!.hasFocus, isTrue);
      expect(tester.testTextInput.isVisible, isTrue);
    });

    testWidgets(
      'search returns from an album to its own tab (repo=$showRepo)',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(home: _SearchShell(showRepo: showRepo)),
        );
        await tester.tap(find.text('Search'));
        await tester.pumpAndSettle();
        final navigator =
            ShellNavigationService.searchTabNavigatorKey.currentState!;
        expect(ShellNavigationService.activeTabNavigator(), same(navigator));
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Album')),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Search'));
        await tester.pumpAndSettle();
        expect(find.text('Album'), findsNothing);
        final field = tester.widget<TextField>(find.byType(TextField));
        expect(field.focusNode!.hasFocus, isTrue);
        expect(tester.testTextInput.isVisible, isTrue);
      },
    );
  }

  testWidgets(
    'search selects its tab before requesting focus and stops when shell is absent',
    (tester) async {
      final owner = Object();
      ShellNavigationService.syncState(currentTabIndex: 0, tabs: _order());
      var selectedSearch = false;
      var focusRequests = 0;
      void onSearch() {
        expect(selectedSearch, isTrue);
        focusRequests++;
      }

      ShellNavigationService.searchRequests.addListener(onSearch);
      addTearDown(() {
        ShellNavigationService.searchRequests.removeListener(onSearch);
        ShellNavigationService.unregisterTabSelectionHandler(owner);
      });
      ShellNavigationService.registerTabSelectionHandler(
        owner: owner,
        handler: (tab) {
          selectedSearch = tab == ShellTab.search;
          ShellNavigationService.syncState(currentTabIndex: 2, tabs: _order());
        },
      );
      ShellNavigationService.requestSearch();
      expect(focusRequests, 0);
      await tester.pump();
      expect(focusRequests, 1);
      ShellNavigationService.unregisterTabSelectionHandler(owner);
      ShellNavigationService.requestSearch();
      expect(focusRequests, 1);
    },
  );

  testWidgets('a search request hands its query to Search once', (
    tester,
  ) async {
    final owner = Object();
    ShellNavigationService.syncState(currentTabIndex: 0, tabs: _order());
    final received = <String?>[];
    void onSearch() =>
        received.add(ShellNavigationService.takePendingSearchQuery());

    ShellNavigationService.searchRequests.addListener(onSearch);
    addTearDown(() {
      ShellNavigationService.searchRequests.removeListener(onSearch);
      ShellNavigationService.unregisterTabSelectionHandler(owner);
    });
    ShellNavigationService.registerTabSelectionHandler(
      owner: owner,
      handler: (_) =>
          ShellNavigationService.syncState(currentTabIndex: 2, tabs: _order()),
    );
    ShellNavigationService.requestSearch(query: '  Song Artist ');
    await tester.pump();
    ShellNavigationService.requestSearch();
    await tester.pump();

    expect(received, ['Song Artist', null]);
    expect(ShellNavigationService.takePendingSearchQuery(), isNull);
  });

  group('ShellNavigationService tab requests', () {
    test('forwards a named tab request to the registered shell', () {
      final owner = Object();
      ShellTab? requestedTab;
      addTearDown(
        () => ShellNavigationService.unregisterTabSelectionHandler(owner),
      );

      ShellNavigationService.registerTabSelectionHandler(
        owner: owner,
        handler: (tab) => requestedTab = tab,
      );

      expect(ShellNavigationService.requestTab(ShellTab.library), isTrue);
      expect(requestedTab, ShellTab.library);
    });

    test('does not remove a newer shell handler', () {
      final oldOwner = Object();
      final currentOwner = Object();
      ShellTab? requestedTab;
      addTearDown(
        () =>
            ShellNavigationService.unregisterTabSelectionHandler(currentOwner),
      );

      ShellNavigationService.registerTabSelectionHandler(
        owner: oldOwner,
        handler: (_) {},
      );
      ShellNavigationService.registerTabSelectionHandler(
        owner: currentOwner,
        handler: (tab) => requestedTab = tab,
      );

      ShellNavigationService.unregisterTabSelectionHandler(oldOwner);

      expect(ShellNavigationService.requestTab(ShellTab.settings), isTrue);
      expect(requestedTab, ShellTab.settings);
    });

    test('reports when no shell can handle the request', () {
      final owner = Object();
      ShellNavigationService.registerTabSelectionHandler(
        owner: owner,
        handler: (_) {},
      );
      ShellNavigationService.unregisterTabSelectionHandler(owner);

      expect(ShellNavigationService.requestTab(ShellTab.library), isFalse);
    });

    testWidgets('View Queue snackbar action requests the Library tab', (
      tester,
    ) async {
      final owner = Object();
      ShellTab? requestedTab;
      addTearDown(
        () => ShellNavigationService.unregisterTabSelectionHandler(owner),
      );
      ShellNavigationService.registerTabSelectionHandler(
        owner: owner,
        handler: (tab) => requestedTab = tab,
      );

      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: Builder(
              builder: (context) => buildViewQueueSnackBarAction(context),
            ),
          ),
        ),
      );

      await tester.tap(find.text('View Queue'));

      expect(requestedTab, ShellTab.library);
    });
  });
}

class _SearchShell extends StatefulWidget {
  const _SearchShell({required this.showRepo});

  final bool showRepo;

  @override
  State<_SearchShell> createState() => _SearchShellState();
}

class _SearchShellState extends State<_SearchShell> {
  final _pages = PageController(initialPage: 1);
  GlobalKey<NavigatorState> get _navigatorKey =>
      ShellNavigationService.searchTabNavigatorKey;
  int get _searchIndex => widget.showRepo ? 3 : 2;
  late final _observer = ShellChromeObserver(_navigatorKey);

  @override
  void initState() {
    super.initState();
    ShellNavigationService.syncState(
      currentTabIndex: 1,
      tabs: _order(showRepo: widget.showRepo),
    );
    ShellNavigationService.registerTabSelectionHandler(
      owner: this,
      handler: (_) {
        ShellNavigationService.syncState(
          currentTabIndex: _searchIndex,
          tabs: _order(showRepo: widget.showRepo),
        );
        _pages.jumpToPage(_searchIndex);
      },
    );
  }

  @override
  void dispose() {
    ShellNavigationService.unregisterTabSelectionHandler(this);
    _observer.detach();
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Column(
      children: [
        TextButton(
          onPressed: ShellNavigationService.requestSearch,
          child: const Text('Search'),
        ),
        Expanded(
          child: PageView.builder(
            controller: _pages,
            itemCount: _searchIndex + 1,
            itemBuilder: (_, index) => index != _searchIndex
                ? const Text('Library')
                : Navigator(
                    key: _navigatorKey,
                    observers: [_observer],
                    onGenerateRoute: (_) => MaterialPageRoute<void>(
                      builder: (_) => const _SearchHome(),
                    ),
                  ),
          ),
        ),
      ],
    ),
  );
}

class _SearchHome extends StatefulWidget {
  const _SearchHome();

  @override
  State<_SearchHome> createState() => _SearchHomeState();
}

class _SearchHomeState extends State<_SearchHome> {
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    ShellNavigationService.searchRequests.addListener(_onSearch);
  }

  void _onSearch() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focus.requestFocus();
    });
  }

  @override
  void dispose() {
    ShellNavigationService.searchRequests.removeListener(_onSearch);
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Scaffold(body: TextField(focusNode: _focus));
}
