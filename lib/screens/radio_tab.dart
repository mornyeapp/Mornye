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
/// switches them with primary tabs, Mornye with a segmented control.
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
    _controller = TabController(
      length: RadioTabPage.values.length,
      initialIndex: radioTabPage.value.index,
      // A segmented control swaps its pages at once; Material tabs slide.
      animationDuration: mornye ? Duration.zero : null,
      vsync: this,
    )..addListener(_followController);
    if (stale != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => stale.dispose());
    }
  }

  @override
  void dispose() {
    radioTabPage.removeListener(_showRequestedPage);
    _controller?.dispose();
    super.dispose();
  }

  void _followController() {
    final controller = _controller!;
    if (controller.indexIsChanging) return;
    radioTabPage.value = RadioTabPage.values[controller.index];
    if (_mornye ?? false) setState(() {});
  }

  void _showRequestedPage() {
    final controller = _controller;
    final index = radioTabPage.value.index;
    if (controller != null && controller.index != index) {
      controller.animateTo(index);
    }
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
    return Scaffold(
      // Stretch overscroll throws inside a NestedScrollView, as in Library.
      body: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(overscroll: false),
        child: NestedScrollView(
          headerSliverBuilder: (context, _) => [
            AppSliverHeader.tabRoot(
              title: l10n.navRadio,
              alignToContent: true,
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
                    ? MornyeSegmentedControl(
                        labels: labels,
                        selectedIndex: controller.index,
                        onChanged: (index) =>
                            radioTabPage.value = RadioTabPage.values[index],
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
            // A segmented control is the only way between Mornye's pages.
            physics: mornye ? const NeverScrollableScrollPhysics() : null,
            children:
                widget.pages ??
                const [
                  RadioView(showHeader: false),
                  PodcastsView(showHeader: false),
                  AudiobooksView(showHeader: false),
                ],
          ),
        ),
      ),
    );
  }
}
