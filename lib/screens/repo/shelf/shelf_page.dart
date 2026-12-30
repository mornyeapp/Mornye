import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/repo/repo_actions.dart';
import 'package:mornye/screens/repo/shelf/shelf_ability.dart';
import 'package:mornye/screens/repo/shelf/shelf_head.dart';
import 'package:mornye/screens/repo/shelf/shelf_item.dart';
import 'package:mornye/screens/repo/shelf/shelf_list.dart';
import 'package:mornye/screens/repo/shelf/shelf_motion.dart';
import 'package:mornye/screens/repo/shelf/shelf_parts.dart';
import 'package:mornye/screens/repo/shelf/shelf_repositories.dart';
import 'package:mornye/screens/repo/shelf/shelf_route.dart';
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_search_field.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/connected_tabs.dart';
import 'package:mornye/widgets/desktop/desktop_top_row.dart';
import 'package:mornye/widgets/error_card.dart';
import 'package:mornye/widgets/loaded_sliver_fade_in.dart';
import 'package:mornye/widgets/motion/material_motion_route.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';
import 'package:mornye/widgets/top_bar_frost.dart';
import 'package:mornye/widgets/transition_tap_guard.dart';

/// The Extensions tab in the Material style: one living picture, a tab for
/// everything an extension can bring, and one list.
class ShelfPage extends ConsumerStatefulWidget {
  const ShelfPage({super.key});

  @override
  ConsumerState<ShelfPage> createState() => _ShelfPageState();
}

class _ShelfPageState extends ConsumerState<ShelfPage>
    with RepoActions<ShelfPage>, SingleTickerProviderStateMixin
    implements ShelfRowActions, ShelfPlaces {
  static const _pointed = Duration(milliseconds: 220);

  final _query = TextEditingController();
  final _field = FocusNode();
  final _scroll = ScrollController();
  final _list = ScrollController();
  final _icons = <String, GlobalKey>{};
  final _picture = GlobalKey();
  final _head = GlobalKey();

  /// The search of a touch screen, which takes the place of the picture.
  late final _search = AnimationController(vsync: this);
  bool _searching = false;
  String _asked = '';

  ExtensionAbility? _ability;
  Timer? _pointing;
  ShelfRoute? _route;
  final _taken = ProxyAnimation(kAlwaysDismissedAnimation);
  late final _revealed = ControlFade(
    _taken.drive(const OpeningRamp(ShelfRoute.coveredAt, 0)),
  );

  /// Whether [_route] has been drawn, and not only laid out unseen.
  bool _handed = false;

  /// The page that has the picture and an icon of this one. One that slides
  /// in leaves them here.
  ShelfRoute? get _taker =>
      _handed && !(_route?.slides ?? true) ? _route : null;

  ShelfMotion get _motion => ref.read(shelfMotionProvider);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    ShellNavigationService.registerPageSearch(owner: this, open: _pageSearch);
  }

  @override
  void dispose() {
    ShellNavigationService.unregisterPageSearch(this);
    _pointing?.cancel();
    _revealed.dispose();
    _taken.parent = null;
    _search.dispose();
    _query.dispose();
    _field.dispose();
    _scroll.dispose();
    _list.dispose();
    super.dispose();
  }

  // ---- what the rows do

  @override
  GlobalKey iconKeyOf(ShelfItem item) =>
      _icons.putIfAbsent(item.key, GlobalKey.new);

  @override
  void openItem(ShelfItem item) {
    final previous = _route;
    ShelfReturn? resume;
    if (previous != null) {
      if (previous.id != item.id) return;
      resume = previous.takeReturn();
      if (resume == null) return;
    }
    HapticFeedback.selectionClick();
    FocusManager.instance.primaryFocus?.unfocus();
    _pointing?.cancel();
    _motion.hover(null);
    unawaited(
      openShelfItem(
        context,
        item.id,
        offer: item.offer,
        places: this,
        resume: resume,
      ),
    );
  }

  @override
  void installItem(ShelfItem item) {
    HapticFeedback.lightImpact();
    unawaited(
      installExtension(
        item.offer!,
        action: SnackBarAction(
          label: context.l10n.shelfOpen,
          onPressed: () {
            if (mounted) openItem(item);
          },
        ),
      ),
    );
  }

  @override
  void updateItem(ShelfItem item) {
    HapticFeedback.lightImpact();
    unawaited(updateExtension(item.offer!));
  }

  void _updateAll(List<ShelfItem> items) {
    HapticFeedback.lightImpact();
    for (final item in items) {
      unawaited(updateExtension(item.offer!, quiet: true));
    }
  }

  @override
  void pointAt(ShelfItem item, {required bool over}) {
    _pointing?.cancel();
    if (over) {
      _pointing = Timer(_pointed, () {
        if (mounted && _route == null) _motion.hover(item.key);
      });
    } else if (_motion.picture.hovered == item.key) {
      _pointing = Timer(_pointed ~/ 2, () {
        if (mounted) _motion.hover(null);
      });
    }
  }

  // ---- the page of one extension

  @override
  RenderObject? get picture => _picture.currentContext?.findRenderObject();

  @override
  RenderObject? iconOf(String id) =>
      _icons[id.toLowerCase()]?.currentContext?.findRenderObject();

  @override
  ShelfPictureLook get pictureLook {
    final card = _picture.currentWidget;
    final box = picture;
    if (card is! _PictureCard || box is! RenderBox || !box.hasSize) {
      return (picture: 1, line: 1);
    }
    final look = card.lookAt(box.size.height);
    // Beside a list the picture stays where it is while somebody searches.
    if (card.tall == null) return look;
    return (
      picture: look.picture * _pictureUnderSearch(_search.value),
      line: look.line,
    );
  }

  @override
  void opened(ShelfRoute route) {
    _taken.parent = route.entranceAnimation;
    setState(() {
      _route = route;
      _handed = route.resume != null;
    });
    // The first layout of a page is not shown. Its row would be without an
    // icon for a frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _route == route && !_handed) {
        setState(() => _handed = true);
      }
    });
    unawaited(
      route.popped.whenComplete(() {
        // One that only folds away keeps what it showed.
        if (!mounted || (_route != null && _route != route)) return;
        if (pictureLook.picture == 0) return;
        _show();
      }),
    );
    void restore() {
      if (!mounted || _route != route) return;
      _taken.parent = kAlwaysDismissedAnimation;
      setState(() {
        _route = null;
        _handed = false;
      });
    }

    // The picture and the icon must be back in the very frame that removes
    // the page. Waiting for completed alone leaves their places empty.
    route.entranceAnimation!.addStatusListener((status) {
      if (status == AnimationStatus.dismissed && !route.isActive) restore();
    });
    // Removing a route outright can skip the closing animation.
    unawaited(route.completed.whenComplete(restore));
  }

  /// Has the picture show this page's tab, in the colours of the app.
  void _show() {
    final motion = _motion;
    motion
      ..arrange(_ability)
      ..paintWith(Theme.of(context).colorScheme, settingsGroupColor(context));
  }

  void _turnTo(ExtensionAbility? ability) {
    HapticFeedback.selectionClick();
    final same = ability == _ability;
    if (!same) {
      setState(() => _ability = ability);
      _show();
    }
    final list = _list.hasClients ? _list : _scroll;
    if (!list.hasClients) return;
    // The tabs stay where they are; what is under them begins anew.
    final top = same || list == _list ? 0.0 : _pinnedOffset;
    if (list.offset <= top) return;
    final motion = AppMotion.surface(context);
    unawaited(
      list.animateTo(top, duration: motion.duration, curve: motion.curve),
    );
  }

  // ---- search

  /// The bar that the head of the list stops under.
  double get _bar => MediaQuery.paddingOf(context).top + kToolbarHeight;

  RenderShelfHead? get _headBox =>
      switch (_head.currentContext?.findRenderObject()) {
        final RenderShelfHead head when head.geometry != null => head,
        _ => null,
      };

  double get _restingOffset => _headBox?.restingOffset(_bar) ?? 0;
  double get _pinnedOffset => _headBox?.pinnedOffset(_bar) ?? 0;

  bool _pageSearch() {
    if (!mounted ||
        !TickerMode.valuesOf(context).enabled ||
        !(ModalRoute.of(context)?.isCurrent ?? true) ||
        !ref.read(repoProvider).hasRegistryUrls) {
      return false;
    }
    _openSearch();
    return true;
  }

  void _openSearch() {
    if (isDesktopPlatform) {
      _query.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _query.text.length,
      );
      return _field.requestFocus();
    }
    setState(() {
      _searching = true;
      _ability = null;
    });
    _show();
    _moveSearch(open: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _searching) _field.requestFocus();
    });
  }

  void _closeSearch() {
    _query.clear();
    _field.unfocus();
    setState(() {
      _searching = false;
      _asked = '';
    });
    _moveSearch(open: false);
  }

  void _moveSearch({required bool open}) {
    final motion = AppMotion.surface(context);
    unawaited(
      _search
          .animateTo(
            open ? 1 : 0,
            duration: motion.duration,
            curve: motion.curve,
          )
          .orCancel
          .catchError((Object _) {}),
    );
    if (_list.hasClients || !_scroll.hasClients) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final to = open ? _restingOffset : 0.0;
      if (motion.duration == Duration.zero) return _scroll.jumpTo(to);
      unawaited(
        _scroll.animateTo(to, duration: motion.duration, curve: motion.curve),
      );
    });
  }

  void _ask(String query) {
    if (query == _asked) return;
    final started = _asked.trim().isEmpty && query.trim().isNotEmpty;
    setState(() {
      _asked = query;
      if (started) _ability = null;
    });
    if (started) _show();
  }

  @override
  Widget build(BuildContext context) {
    final motion = ref.watch(shelfMotionProvider);
    final items = ref.watch(shelfItemsProvider);
    final store = ref.watch(
      repoProvider.select(
        (state) => (
          ready: state.isInitialized,
          known: state.knowsRepositories,
          awaits: state.awaitsExtensions,
          error: state.error,
          sourced: state.hasRegistryUrls,
          offers: state.extensions.isNotEmpty,
        ),
      ),
    );
    final l10n = context.l10n;
    final size = MediaQuery.sizeOf(context);
    final beside = shelfBeside(context);
    final phone = materialPhoneLayout(context);
    final visible = TickerMode.valuesOf(context).enabled;
    final abilities = [
      for (final ability in ExtensionAbility.values)
        if (items.any((item) => item.brings(ability))) ability,
    ];
    if (_ability != null && items.isNotEmpty && !abilities.contains(_ability)) {
      _ability = null;
    }
    if (_route == null && visible) {
      // Another page may have had the picture meanwhile.
      if (motion.picture.only != null || motion.picture.ability != _ability) {
        motion.arrange(_ability);
      }
      motion.paintWith(
        Theme.of(context).colorScheme,
        settingsGroupColor(context),
      );
    }
    final waits =
        !store.offers &&
        items.isEmpty &&
        store.error == null &&
        (!store.ready || store.awaits);
    // Saved repositories that are still being read are not missing.
    final fails =
        !store.offers && store.error != null && (!store.ready || store.sourced);
    final invites = !waits && !fails && store.known && !store.sourced;
    final view = _View(
      page: this,
      items: items,
      abilities: abilities,
      beside: beside,
      phone: phone,
      margin: beside || !phone ? (beside ? 24 : 28) : 16,
      waits: waits,
      rows: !waits && items.isNotEmpty,
      below: [
        if (waits)
          ShelfListSkeleton(columns: beside || phone ? 1 : 2)
        else if (fails)
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 24),
            child: ErrorCard(
              title: l10n.storeLoadError,
              error: context.friendlyError(store.error!),
              colorScheme: Theme.of(context).colorScheme,
              onRetry: () => unawaited(refreshRepositories()),
            ),
          )
        else if (invites)
          Padding(
            padding: EdgeInsets.only(top: items.isEmpty ? 8 : 20, bottom: 24),
            child: ShelfInvite(error: store.error),
          )
        else if (items.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 14, 4, 24),
            child: Text(
              l10n.storeEmptyNoExtensions,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
    final header = AppSliverHeader.tabRoot(
      title: l10n.extensionsTitle,
      headBelow: !beside,
      // Beside the picture the list goes up behind the large title's room.
      ground: beside ? kAlwaysDismissedAnimation : kAlwaysCompleteAnimation,
      actions: [
        if (store.sourced && !isDesktopPlatform)
          AppIconButton(
            icon: const Icon(Icons.search),
            tooltip: l10n.storeSearch,
            onPressed: _searching ? _closeSearch : _openSearch,
          ),
        if (store.sourced)
          AppIconButton(
            icon: const Icon(Icons.link),
            tooltip: l10n.storeRepositoriesTitle,
            onPressed: () => unawaited(showShelfRepositories(context)),
          ),
        if (store.sourced && isDesktopPlatform)
          SizedBox(
            width: DesktopWindowButtonRoom.searchWidth(context),
            child: AppSearchField(
              key: const ValueKey('store-toolbar-search'),
              controller: _query,
              focusNode: _field,
              compact: true,
              hintText: l10n.storeSearch,
              clearTooltip: l10n.dialogClear,
              samplesBackdrop: false,
              onChanged: _ask,
              onClear: () => _ask(''),
            ),
          ),
      ],
    );
    final Widget body;
    if (beside) {
      body = CustomScrollView(
        physics: const NeverScrollableScrollPhysics(),
        slivers: [
          header,
          SliverLayoutInfoBuilder<double>(
            select: (constraints) => constraints.precedingScrollExtent,
            builder: (context, above) => SliverFillRemaining(
              child: _Beside(view: view, above: above),
            ),
          ),
        ],
      );
    } else {
      body = AppRefreshIndicator(
        onRefresh: refreshRepositories,
        child: CustomScrollView(
          controller: _scroll,
          keyboardDismissBehavior: searchedListKeyboard,
          slivers: [
            header,
            AppRefreshIndicator.sliver(),
            _UprightHead(view: view, height: size.height),
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: view.margin),
              sliver: view.list(
                context,
                least: _searching
                    ? size.height - _bar - 140 - context.navBarBottomInset
                    : 0,
              ),
            ),
            const NavBarSliverSpacer(),
          ],
        ),
      );
    }
    return PopScope(
      canPop: !_searching,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _searching) _closeSearch();
      },
      child: ShelfViewer(
        enabled: _route == null,
        child: _revealed.controls(child: Scaffold(body: body)),
      ),
    );
  }
}

/// What both forms of the page put in their places.
class _View {
  const _View({
    required this.page,
    required this.items,
    required this.abilities,
    required this.beside,
    required this.phone,
    required this.margin,
    required this.waits,
    required this.rows,
    required this.below,
  });

  final _ShelfPageState page;
  final List<ShelfItem> items;
  final List<ExtensionAbility> abilities;
  final bool beside;
  final bool phone;
  final double margin;

  /// Whether what there is to list is still on its way.
  final bool waits;

  /// Whether there are extensions to list.
  final bool rows;

  /// What stands under them, or in their place.
  final List<Widget> below;

  bool get hasTabs => rows && abilities.isNotEmpty;

  static double get tabHeight => isDesktopPlatform ? 40 : 46;

  Widget tabs({EdgeInsets padding = EdgeInsets.zero}) => Builder(
    builder: (context) => ConnectedTabs<(ExtensionAbility?,)>(
      tabs: [(null,), for (final ability in abilities) (ability,)],
      selected: (page._ability,),
      label: (tab) =>
          tab.$1?.title(context.l10n) ?? context.l10n.storeFilterAll,
      onSelected: (tab) => page._turnTo(tab.$1),
      height: tabHeight,
      padding: padding,
    ),
  );

  Widget field(BuildContext context) => AppSearchField(
    key: const ValueKey('store-search'),
    controller: page._query,
    focusNode: page._field,
    hintText: context.l10n.storeSearch,
    clearTooltip: context.l10n.dialogClear,
    samplesBackdrop: false,
    prefixIcon: IconButton(
      icon: const Icon(Icons.arrow_back),
      tooltip: MaterialLocalizations.of(context).backButtonTooltip,
      onPressed: page._closeSearch,
    ),
    onChanged: page._ask,
    onClear: () => page._ask(''),
  );

  static double fieldHeight(BuildContext context) =>
      math.max(56, MediaQuery.textScalerOf(context).scale(16) * 1.5 + 32);

  /// The picture, [tall] before anything scrolls.
  Widget card(BuildContext context, {double? tall}) => _PictureCard(
    key: page._picture,
    tall: tall,
    items: items,
    ability: page._ability,
    // The page of an extension has it for now.
    away: page._taker != null,
    onTap: (key) {
      final item = items.where((item) => item.key == key).firstOrNull;
      if (item != null) page.openItem(item);
    },
    onUpdate: page._updateAll,
  );

  /// The rows and what is under them.
  Widget list(BuildContext context, {double least = 0}) => LoadedSliverFadeIn(
    key: const ValueKey('list'),
    loading: waits,
    sliver: SliverMainAxisGroup(
      slivers: [
        if (rows)
          SliverLayoutInfoBuilder<double>(
            select: (constraints) => constraints.crossAxisExtent,
            builder: (context, width) => ShelfList(
              items: items,
              ability: page._ability,
              query: page._asked,
              width: width,
              columns: beside || phone ? 1 : 2,
              actions: page,
              away: page._taker?.id.toLowerCase(),
              least: least,
            ),
          ),
        for (final child in below) SliverToBoxAdapter(child: child),
      ],
    ),
  );
}

/// How much of the picture is left while the search takes its place.
double _pictureUnderSearch(double search) =>
    (1 - search.clamp(0.0, 1.0) * 1.8).clamp(0.0, 1.0);

/// The picture and the tabs of a phone or an upright tablet. The picture
/// gives way as the list goes up, and the search takes its place.
class _UprightHead extends StatelessWidget {
  const _UprightHead({required this.view, required this.height});

  final _View view;

  /// How tall the page is.
  final double height;

  @override
  Widget build(BuildContext context) {
    final page = view.page;
    final phone = view.phone;
    final picture = math.min(
      phone ? 292.0 : 392.0,
      math.max(150.0, height * (phone ? .36 : .38)),
    );
    const gap = 16.0, under = 10.0;
    final fieldHeight = _View.fieldHeight(context);
    final motion = AppMotion.surface(context);
    final margin = view.margin;
    final card = view.card(context, tall: picture);
    final tabs = view.tabs(padding: EdgeInsets.symmetric(horizontal: margin));
    return TweenAnimationBuilder<double>(
      tween: Tween(end: view.hasTabs ? 1 : 0),
      duration: motion.duration,
      curve: motion.curve,
      builder: (context, tabbed, _) => AnimatedBuilder(
        animation: page._search,
        builder: (context, _) {
          final asks = page._search.value.clamp(0.0, 1.0);
          final foot = (_View.tabHeight + under) * tabbed;
          final max = mix(picture, fieldHeight, asks) + gap + foot;
          final min = mix(6, fieldHeight + gap, asks) + foot;
          return ShelfHeadSliver(
            key: page._head,
            max: max,
            min: math.min(min, max),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final left = constraints.maxHeight - min;
                final room = math.max(0.0, constraints.maxHeight - foot - gap);
                final covers = 1 - (left / 24).clamp(0.0, 1.0);
                final showing = _pictureUnderSearch(asks);
                return Stack(
                  clipBehavior: Clip.none,
                  children: [
                    // The list passes under this head and the bar above it.
                    Positioned(
                      left: 0,
                      right: 0,
                      top: -page._bar,
                      bottom: 0,
                      child: AbsorbPointer(
                        child: TopBarFrost(amount: covers, toFoot: tabbed > 0),
                      ),
                    ),
                    Positioned(
                      left: margin,
                      right: margin,
                      top: 0,
                      height: room,
                      child: TickerMode(
                        enabled: showing > 0,
                        child: TransitionTapGuard(
                          ignoring: page._searching || showing == 0,
                          child: Opacity(opacity: showing, child: card),
                        ),
                      ),
                    ),
                    if (asks > 0)
                      Positioned(
                        // Without it the field starts over, and loses the
                        // keyboard, as what is before it comes and goes.
                        key: const ValueKey('search'),
                        left: margin,
                        right: margin,
                        top: 0,
                        height: fieldHeight,
                        child: IgnorePointer(
                          ignoring: !page._searching,
                          child: Opacity(
                            opacity: (asks * 2 - 1).clamp(0.0, 1.0),
                            child: Center(child: view.field(context)),
                          ),
                        ),
                      ),
                    if (tabbed > 0)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: under * tabbed,
                        height: _View.tabHeight,
                        child: Opacity(
                          opacity: tabbed.clamp(0.0, 1.0),
                          child: tabs,
                        ),
                      ),
                  ],
                );
              },
            ),
          );
        },
      ),
    );
  }
}

/// The picture at the side of the list, on a computer and on a tablet on its
/// side.
class _Beside extends StatelessWidget {
  const _Beside({required this.view, required this.above});

  final _View view;

  /// How tall the header is, which the list passes under too.
  final double above;

  @override
  Widget build(BuildContext context) {
    final page = view.page;
    final inset = context.navBarBottomInset;
    final fieldHeight = _View.fieldHeight(context);
    final motion = AppMotion.surface(context);
    final list = view.list(context);
    return LayoutBuilder(
      builder: (context, constraints) => Padding(
        padding: EdgeInsets.symmetric(horizontal: view.margin),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.only(bottom: shelfPictureFoot(context)),
              child: SizedBox(
                width: shelfPictureWidth(constraints.maxWidth),
                child: view.card(context),
              ),
            ),
            const SizedBox(width: shelfPictureGap),
            Expanded(
              // The tabs come with the first extensions.
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: view.hasTabs ? 1 : 0),
                duration: motion.duration,
                curve: motion.curve,
                builder: (context, tabs, _) => AnimatedBuilder(
                  animation: page._search,
                  builder: (context, _) {
                    final asks = page._search.value.clamp(0.0, 1.0);
                    final tabbed = math.max(0.0, tabs);
                    return _column(
                      context,
                      list: list,
                      inset: inset,
                      asks: asks,
                      tabbed: tabbed,
                      fieldHeight: fieldHeight,
                    );
                  },
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The search and the tabs over the list, which goes on behind them up to
  /// the top of the page.
  Widget _column(
    BuildContext context, {
    required Widget list,
    required double inset,
    required double asks,
    required double tabbed,
    required double fieldHeight,
  }) {
    final page = view.page;
    final asked = (fieldHeight + 14) * asks;
    final head = asked + _View.tabHeight * tabbed;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          top: head,
          child: AppRefreshIndicator(
            onRefresh: page.refreshRepositories,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  top: -above - head,
                  child: CustomScrollView(
                    controller: page._list,
                    keyboardDismissBehavior: searchedListKeyboard,
                    slivers: [
                      AppRefreshIndicator.sliver(),
                      SliverToBoxAdapter(
                        child: SizedBox(height: above + head + 10 * tabbed),
                      ),
                      list,
                      SliverToBoxAdapter(child: SizedBox(height: inset + 24)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 0,
          right: 0,
          top: -above,
          height: above + head,
          child: AbsorbPointer(
            child: ListTopFrost(controller: page._list, toFoot: tabbed > 0),
          ),
        ),
        if (asks > 0)
          Positioned(
            key: const ValueKey('search'),
            left: 0,
            right: 0,
            top: 0,
            height: fieldHeight,
            child: Opacity(
              opacity: (asks * 2 - 1).clamp(0.0, 1.0),
              child: view.field(context),
            ),
          ),
        if (tabbed > 0)
          Positioned(
            key: const ValueKey('tabs'),
            left: 0,
            right: 0,
            top: asked,
            child: ClipRect(
              clipper: const _SidesOnly(),
              child: Align(
                alignment: Alignment.bottomCenter,
                heightFactor: tabbed,
                child: Opacity(
                  opacity: tabbed.clamp(0.0, 1.0),
                  child: view.tabs(),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Keeps the tabs in their column, but not their pressed shapes in a line.
class _SidesOnly extends CustomClipper<Rect> {
  const _SidesOnly();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, -8, size.width, size.height + 8);

  @override
  bool shouldReclip(_SidesOnly oldClipper) => false;
}

/// The living picture, with a line under it and what can be done at once.
class _PictureCard extends StatelessWidget {
  const _PictureCard({
    super.key,
    this.tall,
    required this.items,
    required this.ability,
    required this.away,
    required this.onTap,
    required this.onUpdate,
  });

  final double? tall;
  final List<ShelfItem> items;
  final ExtensionAbility? ability;
  final bool away;
  final ValueChanged<String> onTap;
  final ValueChanged<List<ShelfItem>> onUpdate;

  /// How much is seen of it and of its line at [height].
  ShelfPictureLook lookAt(double height) => (
    picture: height < 6 ? 0 : (height / 70).clamp(0.0, 1.0),
    line: switch (tall) {
      null => 1.0,
      final tall => ((height / tall - .42) / .42).clamp(0.0, 1.0),
    },
  );

  @override
  Widget build(BuildContext context) {
    if (away) return const SizedBox.expand();
    final caption = items.isEmpty
        ? null
        : _Caption(items: items, ability: ability, onUpdate: onUpdate);
    final motion = AppMotion.surface(context);
    // The cards make room for the line as it comes.
    return TweenAnimationBuilder<double>(
      tween: Tween(end: caption == null ? 0 : 1),
      duration: motion.duration,
      curve: motion.curve,
      builder: (context, said, _) =>
          _card(context, caption, said.clamp(0.0, 1.0)),
    );
  }

  Widget _card(BuildContext context, Widget? caption, double said) {
    final foot = shelfCaptionHeight(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final height = constraints.maxHeight;
        final (:picture, line: shown) = lookAt(height);
        if (picture == 0) return const SizedBox.shrink();
        return Opacity(
          opacity: picture,
          child: Stack(
            fit: StackFit.expand,
            children: [
              ShelfCanvas(
                corners: BorderRadius.circular(math.min(36, height / 2)),
                foot: foot * shown * said,
                onTap: onTap,
              ),
              // Gone before the covers come down to it.
              if (caption != null && shown > .5)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: foot,
                  child: Opacity(
                    opacity: (shown * 2 - 1) * said,
                    child: caption,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// The line at the foot of the picture.
class _Caption extends StatelessWidget {
  const _Caption({
    required this.items,
    required this.ability,
    required this.onUpdate,
  });

  final List<ShelfItem> items;
  final ExtensionAbility? ability;
  final ValueChanged<List<ShelfItem>> onUpdate;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final ability = this.ability;
    final ready = [
      for (final item in items)
        if (item.hasUpdate && !item.busy) item,
    ];
    final coming = [
      for (final item in items)
        if (item.busy && item.installed) item,
    ];
    final here = items.where((item) => item.installed).length;
    final line = ability != null
        ? items.any(
                (item) =>
                    item.installed && item.enabled && item.brings(ability),
              )
              ? ability.caption(l10n)
              : ability.missing(l10n)
        : coming.isNotEmpty && ready.isEmpty
        ? coming.map((item) => item.name).join(', ')
        : ready.isNotEmpty
        ? l10n.shelfUpdatesReady(ready.length)
        : here > 0
        ? l10n.shelfInstalledCount(here)
        : l10n.shelfPickFirst;
    final updates = ability == null && (ready.isNotEmpty || coming.isNotEmpty);
    return ShelfCaption(
      line: line,
      turn: ability?.hueTurn ?? 0,
      trailing: !updates
          ? null
          : ready.isEmpty
          ? ShelfButton(
              key: const ValueKey('updating'),
              label: l10n.shelfUpdating,
              height: isDesktopPlatform ? 40 : 44,
              onPressed: null,
              fill: (picture) =>
                  coming.fold(
                    0.0,
                    (sum, item) => sum + picture.fillOf(item.key),
                  ) /
                  coming.length,
            )
          : ShelfButton(
              key: const ValueKey('update-all'),
              label: ready.length == 1 ? l10n.storeUpdate : l10n.shelfUpdateAll,
              height: isDesktopPlatform ? 40 : 44,
              onPressed: () => onUpdate(ready),
            ),
    );
  }
}
