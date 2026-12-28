import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/audiobooks/audiobook_widgets.dart';
import 'package:mornye/widgets/audiobooks/audiobooks_view.dart';
import 'package:mornye/widgets/holiday_snow.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/podcasts/podcasts_view.dart';
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:mornye/widgets/radio/radio_tab_toolbar.dart';
import 'package:mornye/widgets/radio/radio_view.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/shared_axis_page_switch.dart';

/// The pages of the Radio tab, in the order its switcher lists them.
enum RadioTabPage { stations, podcasts, audiobooks }

/// The glyph of [page]'s kind, wherever an item of it has no art. Artists
/// already take the microphone in Mornye.
IconData radioTabPageIcon(RadioTabPage page, {required bool mornye}) =>
    switch (page) {
      RadioTabPage.stations =>
        mornye
            ? CupertinoIcons.dot_radiowaves_left_right
            : Icons.radio_outlined,
      RadioTabPage.podcasts =>
        mornye ? CupertinoIcons.antenna_radiowaves_left_right : Icons.podcasts,
      RadioTabPage.audiobooks => audiobookIcon(mornye: mornye),
    };

/// The page the Radio tab shows. A link that opens a show sets it first.
final radioTabPage = ValueNotifier<RadioTabPage>(RadioTabPage.stations);

/// Live radio, podcasts and audiobooks under one destination. Material
/// switches them with pills (a television with primary tabs), Mornye with a
/// segmented control; a sideways swipe works on phones and tablets.
class RadioTab extends StatefulWidget implements WideContentPage {
  const RadioTab({super.key, this.pages});

  /// Stand-ins for the three pages, in [RadioTabPage] order.
  @visibleForTesting
  final List<Widget>? pages;

  @override
  State<RadioTab> createState() => _RadioTabState();
}

class _RadioTabState extends State<RadioTab> with TickerProviderStateMixin {
  TabController? _controller;
  bool? _mornye;

  /// The refreshed Material pager, whose picked page fades in past no other
  /// as the Library's does; null where a [TabBarView] holds the pages.
  PageController? _pager;

  /// The page nearest the middle of the screen. A swipe moves the segmented
  /// control's selection as it passes halfway, before the page settles.
  final _nearest = ValueNotifier<int>(radioTabPage.value.index);

  /// Each page's buttons, and on a computer its search, for the Material
  /// header.
  final _tools = [
    for (final _ in RadioTabPage.values) ValueNotifier<RadioTabTools?>(null),
  ];

  @override
  void initState() {
    super.initState();
    radioTabPage.addListener(_showRequestedPage);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final mornye = context.isMornye;
    if (mornye == _mornye) return;
    _mornye = mornye;
    final stale = _controller;
    final controller = _controller = TabController(
      length: RadioTabPage.values.length,
      initialIndex: radioTabPage.value.index,
      // A tapped segment or a computer's pill swaps its page at once; the
      // pages of Material phones and tablets slide.
      animationDuration: mornye || isDesktopPlatform ? Duration.zero : null,
      vsync: this,
    )..addListener(_followController);
    controller.animation!.addListener(_followSwipe);
    _nearest.value = controller.index;
    final stalePager = _pager;
    _pager = !mornye && materialRefreshedLayout(context)
        ? PageController(initialPage: controller.index)
        : null;
    if (stale != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        stale.dispose();
        stalePager?.dispose();
      });
    }
  }

  @override
  void dispose() {
    radioTabPage.removeListener(_showRequestedPage);
    _controller?.dispose();
    _pager?.dispose();
    _nearest.dispose();
    for (final tools in _tools) {
      tools.dispose();
    }
    super.dispose();
  }

  void _followController() {
    final controller = _controller!;
    if (controller.indexIsChanging) return;
    radioTabPage.value = RadioTabPage.values[controller.index];
    if ((_mornye ?? false) || isDesktopPlatform) setState(() {});
  }

  void _followSwipe() {
    final position = _controller?.animation?.value;
    if (position == null) return;
    _nearest.value = position.round().clamp(0, RadioTabPage.values.length - 1);
  }

  void _showRequestedPage() {
    final controller = _controller;
    final index = radioTabPage.value.index;
    final pager = _pager;
    if (controller != null && pager != null) {
      if (controller.index != index && !controller.indexIsChanging) {
        // The pills crossfade the two picked.
        controller.index = index;
      }
      SharedAxisPageSwitch.animateToPage(
        pager,
        index,
        motion: AppMotion.spatialSlow(
          context,
          const AppMotionSpec(Duration(milliseconds: 300), Curves.easeOutCubic),
        ),
      );
      return;
    }
    if (controller != null && controller.index != index) {
      controller.animateTo(index);
    }
  }

  /// Moves the selection as the pages slide, as a [TabBarView] drives its
  /// tabs, and settles it on the page they rest on.
  bool _followPager(ScrollNotification notification) {
    final controller = _controller;
    final metrics = notification.metrics;
    if (controller == null ||
        notification.depth != 0 ||
        metrics is! PageMetrics ||
        controller.indexIsChanging) {
      return false;
    }
    final page = metrics.page;
    if (page == null) return false;
    if (notification is ScrollUpdateNotification) {
      if ((page - controller.index).abs() > 1) {
        controller.index = page.round();
      }
      controller.offset = (page - controller.index).clamp(-1.0, 1.0);
    } else if (notification is ScrollEndNotification) {
      controller.index = page.round();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final controller = _controller!;
    final mornye = context.isMornye;
    final inset = wideListInset(context);
    final labels = [
      l10n.libraryLiveRadio,
      l10n.libraryPodcasts,
      l10n.libraryAudiobooks,
    ];
    final pages =
        widget.pages ??
        const [
          RadioView(showHeader: false),
          PodcastsView(showHeader: false),
          AudiobooksView(showHeader: false),
        ];
    final pager = _pager;
    // A computer's pages each lead with one toolbar: the switcher, then the
    // page's own buttons and search, as a Library section's.
    if (isDesktopPlatform) {
      return Scaffold(
        body: RadioTabScope(
          labels: labels,
          selected: controller.index,
          onSelected: (index) =>
              radioTabPage.value = RadioTabPage.values[index],
          child: pager == null
              ? _DesktopPages(index: controller.index, pages: pages)
              // The title and pills hold still over the phone's switch; only
              // the page's own tools change with it. Pages keep their place.
              : Column(
                  children: [
                    MaterialRadioTabBar(tools: _tools[controller.index]),
                    Expanded(
                      child: _pages(pager, [
                        for (final (index, page) in pages.indexed)
                          RadioTabToolsSlot(
                            tools: _tools[index],
                            child: _AlivePage(
                              current: index == controller.index,
                              child: page,
                            ),
                          ),
                      ], physics: const NeverScrollableScrollPhysics()),
                    ),
                  ],
                ),
        ),
      );
    }
    return Scaffold(
      // Stretch overscroll throws inside a NestedScrollView, as in Library.
      // Its outer list skips the shared scroll behaviour's snow backdrop.
      body: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(overscroll: false),
        child: SnowBackdrop(
          child: NestedScrollView(
            headerSliverBuilder: (context, _) => [
              AppSliverHeader.tabRoot(
                title: l10n.navRadio,
                alignToContent: true,
                // The desktop sidebar's account row already opens the profile.
                titleTrailing: mornye ? const HomeProfileButton() : null,
                // The shown page's search and More buttons.
                headingEnd: pager == null
                    ? null
                    : ValueListenableBuilder<int>(
                        valueListenable: _nearest,
                        builder: (context, page, _) => Padding(
                          padding: EdgeInsetsDirectional.only(end: inset),
                          child: RadioTabToolsView(
                            tools: _tools[page],
                            page: page,
                          ),
                        ),
                      ),
              ),
              if (materialRefreshedLayout(context))
                SliverToBoxAdapter(child: _pills(controller, labels, inset))
              else
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(
                      touchPageMargin(context) + inset,
                      mornye ? 8 : 12,
                      touchPageMargin(context) + inset,
                      4,
                    ),
                    child: mornye
                        ? ValueListenableBuilder<int>(
                            valueListenable: _nearest,
                            builder: (context, nearest, _) =>
                                // A tablet's whole width would pull the
                                // names far apart.
                                Align(
                                  alignment: AlignmentDirectional.centerStart,
                                  heightFactor: 1,
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 480,
                                    ),
                                    child: MornyeSegmentedControl(
                                      labels: labels,
                                      selectedIndex: nearest,
                                      onChanged: (index) => radioTabPage.value =
                                          RadioTabPage.values[index],
                                    ),
                                  ),
                                ),
                          )
                        : TabBar(
                            controller: controller,
                            isScrollable: true,
                            tabAlignment: TabAlignment.start,
                            tabs: [
                              for (final label in labels) Tab(text: label),
                            ],
                          ),
                  ),
                ),
            ],
            body: switch (pager) {
              final pager? => _pages(pager, [
                for (final (index, page) in pages.indexed)
                  RadioTabToolsSlot(tools: _tools[index], child: page),
              ], physics: const ClampingScrollPhysics()),
              null => TabBarView(
                controller: controller,
                // A page swapped in at once would show its loading rows for a
                // frame on every return, so Mornye keeps the pages it has shown.
                children: mornye
                    ? [
                        for (final (index, page) in pages.indexed)
                          _KeptPage(
                            current: index == controller.index,
                            child: page,
                          ),
                      ]
                    : pages,
              ),
            },
          ),
        ),
      ),
    );
  }

  /// The refreshed Material pages: a picked pill fades through to its page,
  /// and where [physics] allows, a swipe drags them.
  Widget _pages(
    PageController pager,
    List<Widget> pages, {
    required ScrollPhysics physics,
  }) => NotificationListener<ScrollNotification>(
    onNotification: _followPager,
    child: SharedAxisPageSwitch(
      controller: pager,
      child: PageView(controller: pager, physics: physics, children: pages),
    ),
  );

  /// Material switches the pages with the Library's pills, whose fill
  /// follows a swipe between them.
  Widget _pills(TabController controller, List<String> labels, double inset) {
    final animation = controller.animation!;
    return SingleChildScrollView(
      key: const ValueKey('radio-page-pills'),
      scrollDirection: Axis.horizontal,
      // Pills carry 4dp of their gap on each side.
      padding: EdgeInsets.fromLTRB(12 + inset, 4, 12 + inset, 0),
      child: AnimatedBuilder(
        animation: animation,
        builder: (context, _) => RadioTabPills(
          labels: labels,
          selected: controller.index,
          // 1 on the shown page, easing to 0 one page away.
          selection: (index) =>
              (1 - (animation.value - index).abs()).clamp(0.0, 1.0),
          onSelected: (index) =>
              radioTabPage.value = RadioTabPage.values[index],
        ),
      ),
    );
  }
}

/// A Mornye computer's pages, each built at its first showing and kept with
/// its scroll offset after.
class _DesktopPages extends StatefulWidget {
  const _DesktopPages({required this.index, required this.pages});

  final int index;
  final List<Widget> pages;

  @override
  State<_DesktopPages> createState() => _DesktopPagesState();
}

class _DesktopPagesState extends State<_DesktopPages> {
  final _shown = <int>{};

  @override
  Widget build(BuildContext context) {
    _shown.add(widget.index);
    return IndexedStack(
      index: widget.index,
      children: [
        for (final (index, page) in widget.pages.indexed)
          KeyedSubtree(
            key: ValueKey(index),
            child: !_shown.contains(index)
                ? const SizedBox.shrink()
                : TickerMode(
                    enabled: index == widget.index,
                    child: ExcludeFocus(
                      excluding: index != widget.index,
                      child: page,
                    ),
                  ),
          ),
      ],
    );
  }
}

/// A Material computer's page in the pager, kept with its scroll offset
/// after its first showing.
class _AlivePage extends StatefulWidget {
  const _AlivePage({required this.current, required this.child});

  final bool current;
  final Widget child;

  @override
  State<_AlivePage> createState() => _AlivePageState();
}

class _AlivePageState extends State<_AlivePage>
    with AutomaticKeepAliveClientMixin<_AlivePage> {
  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return TickerMode(
      enabled: widget.current,
      child: ExcludeFocus(excluding: !widget.current, child: widget.child),
    );
  }
}

/// A page that stays built after its first showing. Only the page on screen
/// scrolls with the header: the others leave it until they are shown again.
class _KeptPage extends StatefulWidget {
  const _KeptPage({required this.current, required this.child});

  final bool current;
  final Widget child;

  @override
  State<_KeptPage> createState() => _KeptPageState();
}

class _KeptPageState extends State<_KeptPage>
    with AutomaticKeepAliveClientMixin<_KeptPage> {
  _PageScrollController? _scroll;

  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The header keeps one controller for as long as its pages are mounted.
    _scroll ??= _PageScrollController(
      PrimaryScrollController.of(context),
      linked: widget.current,
    );
  }

  @override
  void didUpdateWidget(_KeptPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _scroll!.linked = widget.current;
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return TickerMode(
      enabled: widget.current,
      child: ExcludeFocus(
        excluding: !widget.current,
        child: PrimaryScrollController(
          controller: _scroll!,
          automaticallyInheritForPlatforms: TargetPlatform.values.toSet(),
          child: widget.child,
        ),
      ),
    );
  }
}

/// Hands a page's scroll position to the header's controller while the page
/// is shown. A nested header scrolls every position it holds as one, and a
/// scroll view cannot be moved to it from another kind of controller.
class _PageScrollController extends ScrollController {
  _PageScrollController(this.header, {required bool linked}) : _linked = linked;

  final ScrollController header;
  bool _linked;

  set linked(bool value) {
    if (value == _linked) return;
    _linked = value;
    for (final position in positions) {
      value ? header.attach(position) : header.detach(position);
    }
  }

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => header.createScrollPosition(physics, context, oldPosition);

  @override
  void attach(ScrollPosition position) {
    super.attach(position);
    if (_linked) header.attach(position);
  }

  @override
  void detach(ScrollPosition position) {
    if (_linked) header.detach(position);
    super.detach(position);
  }
}
