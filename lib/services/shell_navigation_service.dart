import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';

enum ShellTab { home, library, radio, repository, settings, search }

/// Whether a window of [size] has the phone layout.
bool shellPhoneLayout(Size size) => size.shortestSide < 600;

/// Whether Settings is a destination. Desktop and TV always list it, a
/// Material phone or tablet while Radio leaves the bar room. Elsewhere Home's
/// profile button opens it.
bool shellSettingsIsTab({required bool mornye, required bool showRadio}) =>
    isDesktopPlatform || isAndroidTv || (!mornye && !showRadio);

/// The destinations in order: Home, Library, Radio when switched on, the
/// Store when shown, Search, then Settings where it is a destination.
List<ShellTab> shellTabOrder({
  required bool showRadio,
  required bool showStore,
  required bool settingsTab,
}) => [
  ShellTab.home,
  ShellTab.library,
  if (showRadio) ShellTab.radio,
  if (showStore) ShellTab.repository,
  ShellTab.search,
  if (settingsTab) ShellTab.settings,
];

class ShellNavigationService {
  static final searchRequests = ValueNotifier<int>(0);
  static final chromeBrightness = ValueNotifier<Brightness?>(null);
  static final chromeSurface = ValueNotifier<Color?>(null);

  /// The artwork of the visible page's hero, which the desktop sidebar shows
  /// blurred under its tint.
  static final chromeBackdrop = ValueNotifier<String?>(null);

  /// How far the visible page has scrolled its hero.
  static final chromeBackdropOffset = ValueNotifier<double>(0);
  static final _visiblePages = <GlobalKey<NavigatorState>, Route<dynamic>?>{};
  static final _chromeScopes =
      <
        Object,
        ({
          ModalRoute<dynamic> route,
          Brightness brightness,
          Color? surface,
          String? backdrop,
        })
      >{};
  static final _backdropOffsets = <Object, double>{};
  static Object? _chromeOwner;
  static bool _chromeUpdateScheduled = false;
  static int _searchGeneration = 0;
  static ({String? query, bool identify})? _launchSearch;

  static void setChromeBrightness({
    required Object owner,
    required ModalRoute<dynamic> route,
    required Brightness brightness,
    Color? surface,
    String? backdrop,
  }) {
    final scope = (
      route: route,
      brightness: brightness,
      surface: surface,
      backdrop: backdrop,
    );
    if (_chromeScopes[owner] == scope) return;
    _chromeScopes[owner] = scope;
    _scheduleChromeUpdate();
  }

  static void clearChromeBrightness(Object owner) {
    _chromeScopes.remove(owner);
    _backdropOffsets.remove(owner);
    _scheduleChromeUpdate();
  }

  /// Records a page's scroll, kept per page so returning to a scrolled page
  /// puts the sidebar's artwork back where the hero is.
  static void setChromeBackdropOffset(Object owner, double offset) {
    _backdropOffsets[owner] = offset;
    if (identical(owner, _chromeOwner)) chromeBackdropOffset.value = offset;
  }

  static void _scheduleChromeUpdate() {
    if (_chromeUpdateScheduled) return;
    _chromeUpdateScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _chromeUpdateScheduled = false;
      final activePage = _visiblePages[_activeTabNavigatorKey()];
      Brightness? brightness;
      Color? surface;
      String? backdrop;
      Object? owner;
      for (final MapEntry(key: scopeOwner, value: scope)
          in _chromeScopes.entries) {
        if (identical(scope.route, activePage)) {
          brightness = scope.brightness;
          surface = scope.surface;
          backdrop = scope.backdrop;
          owner = scopeOwner;
        }
      }
      _chromeOwner = owner;
      chromeBrightness.value = brightness;
      chromeSurface.value = surface;
      chromeBackdrop.value = backdrop;
      chromeBackdropOffset.value = _backdropOffsets[owner] ?? 0;
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  /// Opens Search at its field. A [query] fills the field and runs it there;
  /// [identify] listens for a song nearby instead. One made [atLaunch], from
  /// outside the app, waits for the shell.
  static void requestSearch({
    String? query,
    bool identify = false,
    bool atLaunch = false,
  }) {
    // app_links can replay the launch URL before setup or startup finishes.
    if (!requestTab(ShellTab.search)) {
      if (atLaunch || (query != null && query.trim().isNotEmpty)) {
        _launchSearch = (query: query, identify: identify);
      }
      return;
    }
    _launchSearch = null;
    _pendingIdentify = false;
    final generation = ++_searchGeneration;
    _pendingSearchQuery = null;
    final owner = _tabSelectionOwner;
    // PageView creates Search lazily. Deliver the request after its navigator
    // and focus listener mount, rather than losing the first tap on another tab.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (generation != _searchGeneration ||
          !identical(owner, _tabSelectionOwner) ||
          _tabAtCurrentIndex() != ShellTab.search) {
        return;
      }
      searchTabNavigatorKey.currentState?.popUntil((route) => route.isFirst);
      // An empty query still asks for focus. Keep it pending until the
      // field mounts or becomes visible after a page transition.
      _pendingSearchQuery = query?.trim() ?? '';
      _pendingIdentify = identify;
      searchRequests.value++;
      // Search scrolls to its field and requests focus after layout.
      // Scheduling that frame avoids waiting for another tap to wake it up.
      WidgetsBinding.instance.ensureVisualUpdate();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  static String? _pendingSearchQuery;
  static bool _pendingIdentify = false;

  static bool get hasPendingSearchQuery =>
      _pendingSearchQuery != null || _pendingIdentify;

  /// Whether the last [requestSearch] asked to identify a song, told once.
  static bool takePendingIdentify() {
    final identify = _pendingIdentify;
    _pendingIdentify = false;
    return identify;
  }

  /// The query of the last [requestSearch], given to Search once.
  static String? takePendingSearchQuery() {
    final query = _pendingSearchQuery;
    _pendingSearchQuery = null;
    return query == null || query.isEmpty ? null : query;
  }

  static final GlobalKey<NavigatorState> homeTabNavigatorKey =
      GlobalKey<NavigatorState>();
  static final GlobalKey<NavigatorState> libraryTabNavigatorKey =
      GlobalKey<NavigatorState>();
  static final GlobalKey<NavigatorState> radioTabNavigatorKey =
      GlobalKey<NavigatorState>();
  static final GlobalKey<NavigatorState> repoTabNavigatorKey =
      GlobalKey<NavigatorState>();
  static final GlobalKey<NavigatorState> searchTabNavigatorKey =
      GlobalKey<NavigatorState>();

  static int _currentTabIndex = 0;
  static List<ShellTab> _tabs = const [
    ShellTab.home,
    ShellTab.library,
    ShellTab.search,
  ];
  static Object? _tabSelectionOwner;
  static ValueChanged<ShellTab>? _tabSelectionHandler;
  static bool Function(String id)? _libraryLinkHandler;

  static void registerTabSelectionHandler({
    required Object owner,
    required ValueChanged<ShellTab> handler,
    ShellTab? initialTab,
    bool Function(String id)? libraryLinkHandler,
  }) {
    if (initialTab != null) resetHistory(initialTab: initialTab);
    _tabSelectionOwner = owner;
    _tabSelectionHandler = handler;
    _libraryLinkHandler = libraryLinkHandler;
    if (_launchSearch != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final search = _launchSearch;
        if (search != null && identical(owner, _tabSelectionOwner)) {
          requestSearch(query: search.query, identify: search.identify);
        }
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    }
  }

  static void unregisterTabSelectionHandler(Object owner) {
    if (!identical(_tabSelectionOwner, owner)) return;
    _pendingSearchQuery = null;
    _pendingIdentify = false;
    _tabSelectionOwner = null;
    _tabSelectionHandler = null;
    _libraryLinkHandler = null;
    resetHistory();
  }

  static bool requestTab(ShellTab tab) {
    final handler = _tabSelectionHandler;
    if (handler == null) return false;
    handler(tab);
    return true;
  }

  /// Opens a Library sidebar link (`downloads`, `songs`, ...) where the
  /// shell has them, the Mornye desktop sidebar. Returns false elsewhere, so
  /// callers fall back to [requestTab].
  static bool requestLibraryLink(String id) =>
      _libraryLinkHandler?.call(id) ?? false;

  /// Records the shell's destination: [currentTabIndex] in [tabs], the order
  /// [shellTabOrder] gave.
  static void syncState({
    required int currentTabIndex,
    required List<ShellTab> tabs,
  }) {
    if (_currentTabIndex == currentTabIndex && listEquals(_tabs, tabs)) {
      return;
    }
    _currentTab ??= _tabAtCurrentIndex();
    _currentTabIndex = currentTabIndex;
    _tabs = List.unmodifiable(tabs);
    if (_tabAtCurrentIndex() != ShellTab.search) {
      _pendingSearchQuery = null;
      _pendingIdentify = false;
    }
    // Every destination change reaches the shell here, whether it came from
    // the sidebar, a shortcut or a link, so history records it here too.
    recordTabVisit(_tabAtCurrentIndex());
    _scheduleChromeUpdate();
  }

  static GlobalKey<NavigatorState>? _activeTabNavigatorKey() =>
      switch (_tabAtCurrentIndex()) {
        ShellTab.home => homeTabNavigatorKey,
        ShellTab.library => libraryTabNavigatorKey,
        ShellTab.radio => radioTabNavigatorKey,
        ShellTab.repository => repoTabNavigatorKey,
        ShellTab.search => searchTabNavigatorKey,
        ShellTab.settings => null,
      };

  static Object? _settingsDetailOwner;
  static ValueGetter<NavigatorState?>? _settingsDetailNavigator;

  /// Registers the desktop Settings detail pane, whose pages Escape and Back
  /// close while Settings is the active destination.
  static void registerSettingsDetailNavigator({
    required Object owner,
    required ValueGetter<NavigatorState?> navigator,
  }) {
    _settingsDetailOwner = owner;
    _settingsDetailNavigator = navigator;
  }

  static void unregisterSettingsDetailNavigator(Object owner) {
    if (!identical(_settingsDetailOwner, owner)) return;
    _settingsDetailOwner = null;
    _settingsDetailNavigator = null;
  }

  static Object? _pageSearchOwner;
  static ValueGetter<bool>? _pageSearch;

  /// Lets [owner], a page with a search of its own, answer the Search
  /// command. [open] returns whether that search came up.
  static void registerPageSearch({
    required Object owner,
    required ValueGetter<bool> open,
  }) {
    _pageSearchOwner = owner;
    _pageSearch = open;
  }

  static void unregisterPageSearch(Object owner) {
    if (!identical(_pageSearchOwner, owner)) return;
    _pageSearchOwner = null;
    _pageSearch = null;
  }

  /// Opens the search of the page in front, if it has one.
  static bool openPageSearch() => _pageSearch?.call() ?? false;

  static NavigatorState? activeTabNavigator() =>
      _activeTabNavigatorKey()?.currentState;

  /// A snapshot for asynchronous openers. Looking up the modal route on
  /// the whole tab would subscribe it to every push and pop.
  static Route<dynamic>? visibleTabPage(NavigatorState navigator) {
    final key = navigator.widget.key;
    return key is GlobalKey<NavigatorState> ? _visiblePages[key] : null;
  }

  /// The navigator whose pages Back closes in the active destination.
  /// Settings has no tab navigator; on desktop its detail pane stands in.
  static NavigatorState? activeBackNavigator() {
    final key = _activeTabNavigatorKey();
    if (key != null) return key.currentState;
    return _settingsDetailNavigator?.call();
  }

  static final List<ShellTab> _backHistory = <ShellTab>[];
  static final List<ShellTab> _forwardHistory = <ShellTab>[];
  static ShellTab? _currentTab;
  static bool _isNavigatingHistory = false;

  /// Settings is the one destination that may sit past the bar's tabs.
  static ShellTab _tabAtCurrentIndex() => _currentTabIndex < _tabs.length
      ? _tabs[_currentTabIndex]
      : ShellTab.settings;

  static void recordTabVisit(ShellTab tab) {
    if (_isNavigatingHistory) return;
    if (_currentTab == null) {
      _currentTab = tab;
      return;
    }
    if (_currentTab == tab) return;
    _backHistory.add(_currentTab!);
    _forwardHistory.clear();
    _currentTab = tab;
  }

  /// Whether destination history has an earlier destination. Pages inside
  /// the active destination are closed by the caller before this applies.
  static bool get canNavigateBack => _backHistory.any(_canRevisit);

  /// Whether destination history has a later destination.
  static bool get canNavigateForward => _forwardHistory.any(_canRevisit);

  static bool navigateBack() => _travel(_backHistory, _forwardHistory);

  /// Returns to the destination left by [navigateBack].
  static bool navigateForward() => _travel(_forwardHistory, _backHistory);

  /// A destination can disappear after a visit (the Store hidden), and
  /// history must not step onto the destination already shown. Settings
  /// opens as a page where it is no destination.
  static bool _canRevisit(ShellTab tab) =>
      tab != _currentTab && (tab == ShellTab.settings || _tabs.contains(tab));

  static bool _travel(List<ShellTab> from, List<ShellTab> to) {
    while (from.isNotEmpty && !_canRevisit(from.last)) {
      from.removeLast();
    }
    if (from.isEmpty) return false;
    final target = from.removeLast();
    final current = _currentTab;
    if (current != null) to.add(current);
    _isNavigatingHistory = true;
    try {
      _currentTab = target;
      // Switch destinations as they were left; requestSearch would also
      // reset Search to its field.
      requestTab(target);
    } finally {
      _isNavigatingHistory = false;
    }
    return true;
  }

  @visibleForTesting
  static void resetHistory({ShellTab? initialTab}) {
    _backHistory.clear();
    _forwardHistory.clear();
    _currentTab = initialTab;
    _isNavigatingHistory = false;
  }

  @visibleForTesting
  static List<ShellTab> get backHistoryForTesting =>
      List.unmodifiable(_backHistory);

  @visibleForTesting
  static List<ShellTab> get forwardHistoryForTesting =>
      List.unmodifiable(_forwardHistory);

  @visibleForTesting
  static ShellTab get currentTabForTesting => _currentTab ?? ShellTab.home;
}

/// Track the top page in each tab. Dialogs keep the underlying page's contrast;
/// a pushed album, another tab, or a back gesture restores its own appearance.
class ShellChromeObserver extends NavigatorObserver {
  ShellChromeObserver(this.navigatorKey);

  final GlobalKey<NavigatorState> navigatorKey;
  final _routes = <Route<dynamic>>[];

  void _update() {
    Route<dynamic>? page;
    for (final route in _routes.reversed) {
      if (route is PageRoute<dynamic>) {
        page = route;
        break;
      }
    }
    ShellNavigationService._visiblePages[navigatorKey] = page;
    ShellNavigationService._scheduleChromeUpdate();
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.add(route);
    _update();
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    _update();
  }

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    _routes.remove(route);
    _update();
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final index = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (index >= 0) {
      if (newRoute == null) {
        _routes.removeAt(index);
      } else {
        _routes[index] = newRoute;
      }
    }
    _update();
  }

  void detach() {
    _routes.clear();
    ShellNavigationService._visiblePages.remove(navigatorKey);
    ShellNavigationService._scheduleChromeUpdate();
  }
}
