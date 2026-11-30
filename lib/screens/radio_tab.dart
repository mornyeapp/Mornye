import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/audiobooks/audiobook_widgets.dart';
import 'package:mornye/widgets/audiobooks/audiobooks_view.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/podcasts/podcasts_view.dart';
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:mornye/widgets/radio/radio_view.dart';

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
/// switches them with primary tabs, Mornye with a segmented control, and a
/// sideways swipe changes the page in both.
class RadioTab extends StatefulWidget {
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

  /// The page nearest the middle of the screen. A swipe moves the segmented
  /// control's selection as it passes halfway, before the page settles.
  final _nearest = ValueNotifier<int>(radioTabPage.value.index);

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
      // A tapped segment swaps its page at once; Material tabs slide.
      animationDuration: mornye ? Duration.zero : null,
      vsync: this,
    )..addListener(_followController);
    controller.animation!.addListener(_followSwipe);
    _nearest.value = controller.index;
    if (stale != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => stale.dispose());
    }
  }

  @override
  void dispose() {
    radioTabPage.removeListener(_showRequestedPage);
    _controller?.dispose();
    _nearest.dispose();
    super.dispose();
  }

  void _followController() {
    final controller = _controller!;
    if (controller.indexIsChanging) return;
    radioTabPage.value = RadioTabPage.values[controller.index];
    if (_mornye ?? false) setState(() {});
  }

  void _followSwipe() {
    final position = _controller?.animation?.value;
    if (position == null) return;
    _nearest.value = position.round().clamp(0, RadioTabPage.values.length - 1);
  }

  void _showRequestedPage() {
    final controller = _controller;
    final index = radioTabPage.value.index;
    if (controller != null && controller.index != index) {
      controller.animateTo(index);
    }
  }

  /// Equal segments as wide as the longest label with room around it.
  static double _compactWidth(BuildContext context, List<String> labels) {
    final style = Theme.of(
      context,
    ).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600);
    var widest = 0.0;
    for (final label in labels) {
      final painter = TextPainter(
        text: TextSpan(text: label, style: style),
        maxLines: 1,
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
      )..layout();
      widest = math.max(widest, painter.width);
      painter.dispose();
    }
    return (labels.length * (widest + 32) + 6).clamp(240.0, 480.0);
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
    return Scaffold(
      // Stretch overscroll throws inside a NestedScrollView, as in Library.
      body: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(overscroll: false),
        child: NestedScrollView(
          headerSliverBuilder: (context, _) => [
            AppSliverHeader.tabRoot(
              title: l10n.navRadio,
              alignToContent: true,
              // A Mornye computer lines the title up with Home's.
              contentInset: mornye && isDesktopPlatform
                  ? homeContentInset(context)
                  : null,
              // The desktop sidebar's account row already opens the profile.
              titleTrailing: mornye && !isDesktopPlatform
                  ? const HomeProfileButton()
                  : null,
            ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  16 + inset,
                  mornye ? 8 : 12,
                  16 + inset,
                  4,
                ),
                child: mornye
                    ? ValueListenableBuilder<int>(
                        valueListenable: _nearest,
                        builder: (context, nearest, _) {
                          final control = MornyeSegmentedControl(
                            labels: labels,
                            selectedIndex: nearest,
                            compact: isDesktopPlatform,
                            onChanged: (index) =>
                                radioTabPage.value = RadioTabPage.values[index],
                          );
                          // A computer takes a pointer-sized control as wide
                          // as its labels, centered as a macOS tab view's.
                          if (!isDesktopPlatform) return control;
                          return Center(
                            child: SizedBox(
                              width: _compactWidth(context, labels),
                              child: control,
                            ),
                          );
                        },
                      )
                    : TabBar(
                        controller: controller,
                        isScrollable: true,
                        tabAlignment: TabAlignment.start,
                        tabs: [for (final label in labels) Tab(text: label)],
                      ),
              ),
            ),
          ],
          body: TabBarView(
            controller: controller,
            // On a desktop only the segmented control changes Mornye's page.
            physics: mornye && isDesktopPlatform
                ? const NeverScrollableScrollPhysics()
                : null,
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
        ),
      ),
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
    // A page out of sight runs no animation and holds no keyboard focus.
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
