import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons;
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/home_pin.dart';
import 'package:mornye/providers/home_pins_provider.dart';
import 'package:mornye/providers/library_collections_provider.dart';
import 'package:mornye/screens/home_tab.dart' show homePinRow, showHomePinMenu;
import 'package:mornye/services/shell_navigation_service.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/desktop/desktop_navigation.dart';
import 'package:mornye/widgets/desktop/desktop_sidebar_playlist_menu.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_glass_press.dart';
import 'package:mornye/widgets/mornye_pick_motion.dart';
import 'package:mornye/widgets/mornye_selection_bar.dart';
import 'package:mornye/widgets/mornye_tablet_scope.dart';
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether a tablet in the Mornye style has its tabs at the top or in a
/// sidebar, instead of a phone's bar at the bottom.
bool mornyeTabletLayout(BuildContext context) =>
    context.isMornye &&
    !isDesktopPlatform &&
    !isAndroidTv &&
    !shellPhoneLayout(MediaQuery.sizeOf(context));

const _sidebarKey = 'mornye_tablet_sidebar';
const _foldedKey = 'mornye_tablet_sidebar_folded';

/// Whether a tablet wide enough to hold it beside the page shows its sidebar
/// in place of the tabs.
final mornyeTabletSidebar = ValueNotifier<bool>(false);

/// The sidebar's groups folded to their headings.
final mornyeTabletFolded = ValueNotifier<Set<String>>(const {});

/// Restores the choices a tablet last made.
void restoreMornyeTabletSidebar(SharedPreferences prefs) {
  mornyeTabletSidebar.value = prefs.getBool(_sidebarKey) ?? false;
  mornyeTabletFolded.value = {...?prefs.getStringList(_foldedKey)};
}

void _saveSidebar(bool shown) {
  mornyeTabletSidebar.value = shown;
  unawaited(
    SharedPreferences.getInstance().then(
      (prefs) => prefs.setBool(_sidebarKey, shown),
    ),
  );
}

void _toggleGroup(String id) {
  final folded = {...mornyeTabletFolded.value};
  if (!folded.remove(id)) folded.add(id);
  mornyeTabletFolded.value = folded;
  unawaited(
    SharedPreferences.getInstance().then(
      (prefs) => prefs.setStringList(_foldedKey, [...folded]),
    ),
  );
}

/// A Mornye tablet's window: its tabs in a glass capsule at the top of the
/// page, or the sidebar they turn into, as in the system's own music app.
/// The sidebar stands beside the page where that leaves it a tablet's width
/// and comes over it elsewhere.
class MornyeTabletFrame extends ConsumerStatefulWidget {
  const MornyeTabletFrame({
    super.key,
    required this.destinations,
    required this.selected,
    required this.onSelected,
    required this.onSearch,
    required this.libraryLinks,
    required this.onOpenLibraryLink,
    required this.onOpenPin,
    required this.blurEnabled,
    this.chromeTheme,
    required this.child,
  });

  static const double sidebarWidth = 280;

  /// The narrowest page the sidebar stands beside.
  static const double _narrowestPage = 640;

  /// What a toolbar needs on either side of the tabs to share their row: a
  /// back button with a short title, or a group of three buttons.
  static const double _besideTabs = 190;

  /// Whether a window [width] wide holds the sidebar beside its page.
  static bool holdsSidebar(double width) =>
      width - sidebarWidth >= _narrowestPage;

  final List<DesktopDestination> destinations;
  final ShellTab selected;
  final ValueChanged<ShellTab> onSelected;
  final VoidCallback onSearch;
  final List<DesktopSidebarLink> libraryLinks;
  final ValueChanged<String> onOpenLibraryLink;
  final ValueChanged<HomePin> onOpenPin;
  final bool blurEnabled;

  /// The theme of the tabs over a page whose picture asks for its own.
  final ThemeData? chromeTheme;

  /// The pages with the player over them.
  final Widget child;

  @override
  ConsumerState<MornyeTabletFrame> createState() => _MornyeTabletFrameState();
}

class _MornyeTabletFrameState extends ConsumerState<MornyeTabletFrame>
    with SingleTickerProviderStateMixin {
  late final AnimationController _open;

  /// Whether the sidebar is over a page too narrow to stand beside it.
  bool _over = false;
  bool? _beside;
  bool _dragging = false;

  bool get _shown => _beside! ? mornyeTabletSidebar.value : _over;

  /// Turns the tabs into Select All, the count and Done.
  MornyePickState? _pick;

  void _leavePick() {
    _pick?.motion
      ?..framesTitle = false
      ..removeBar();
  }

  @override
  void initState() {
    super.initState();
    _open = AnimationController(vsync: this);
    mornyeTabletSidebar.addListener(_follow);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pick = MornyePickState.maybeOf(context);
    if (pick?.motion != _pick?.motion) {
      _leavePick();
      pick?.motion
        ?..framesTitle = true
        ..addBar();
    }
    _pick = pick;
    final beside = MornyeTabletFrame.holdsSidebar(MediaQuery.widthOf(context));
    if (beside == _beside) return;
    // A turned tablet starts from the page alone or its kept sidebar.
    _beside = beside;
    _over = false;
    _dragging = false;
    _open.value = _shown ? 1 : 0;
  }

  @override
  void dispose() {
    _leavePick();
    mornyeTabletSidebar.removeListener(_follow);
    _open.dispose();
    super.dispose();
  }

  void _show(bool shown) {
    if (_beside!) {
      // The saved setting already notifies this frame.
      _saveSidebar(shown);
      return;
    }
    _over = shown;
    _follow();
  }

  void _follow([double? velocity]) {
    if (!mounted) return;
    final target = _shown ? 1.0 : 0.0;
    if (_open.value == target) {
      // A second tap can arrive before the first tick. Stop the old
      // direction, and rebuild once when a finger lets go at the edge.
      if (_open.isAnimating || velocity != null) _open.value = target;
      return;
    }
    final spec = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
      mornye: MornyeMotion.standard,
    );
    if (MediaQuery.disableAnimationsOf(context)) {
      _open.value = target;
    } else if (velocity == null) {
      _open.animateTo(target, duration: spec.duration, curve: spec.curve);
    } else {
      _open.animateWith(
        SpringSimulation(
          MornyeMotion.standardSpring,
          _open.value,
          target,
          velocity,
          snapToEnd: true,
        ),
      );
    }
  }

  void _toggle() {
    HapticFeedback.selectionClick();
    _show(!_shown);
  }

  /// A finger pushes the sidebar back over its edge.
  void _dragStart(DragStartDetails _) {
    _dragging = true;
    _open.stop();
  }

  void _drag(DragUpdateDetails details) {
    if (!_dragging) return;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final by = details.primaryDelta! / MornyeTabletFrame.sidebarWidth;
    _open.value = (_open.value + (rtl ? -by : by)).clamp(0.0, 1.0);
  }

  void _dragEnd(DragEndDetails details) {
    if (!_dragging) return;
    _dragging = false;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final speed =
        (details.primaryVelocity ?? 0) *
        (rtl ? -1 : 1) /
        MornyeTabletFrame.sidebarWidth;
    final shown = speed.abs() > 1 ? speed > 0 : _open.value > 0.5;
    if (shown != _shown) {
      if (_beside!) {
        mornyeTabletSidebar.removeListener(_follow);
        _saveSidebar(shown);
        mornyeTabletSidebar.addListener(_follow);
      } else {
        _over = shown;
      }
    }
    _follow(speed);
  }

  void _dragCancel() {
    if (!_dragging) return;
    _dragging = false;
    _follow(0);
  }

  void _picked(VoidCallback open) {
    if (!_beside!) _show(false);
    open();
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final beside = _beside!;
    final sides = rtl ? media.padding.right : media.padding.left;
    final barWidth = MornyeTabletTabBar.widthOf(context, widget.destinations);
    // An upright tablet has its toolbars under the tabs instead.
    final sharesRow =
        (media.size.width - barWidth) / 2 >= MornyeTabletFrame._besideTabs;
    final theme = Theme.of(context);
    // The tabs take the middle of a toolbar, so its title keeps to the start.
    final besideTabs = theme.copyWith(
      appBarTheme: theme.appBarTheme.copyWith(centerTitle: false),
    );
    final bar = Theme(
      data: widget.chromeTheme ?? Theme.of(context),
      child: MornyeTabletTabBar(
        destinations: widget.destinations,
        selected: widget.selected,
        onSelected: widget.onSelected,
        onSearch: widget.onSearch,
        onSidebar: _toggle,
        blurEnabled: widget.blurEnabled,
      ),
    );
    final sidebar = Listener(
      // An accepted horizontal drag sees a cancellation as an end.
      onPointerCancel: (_) => _dragCancel(),
      child: GestureDetector(
        onHorizontalDragStart: _dragStart,
        onHorizontalDragUpdate: _drag,
        onHorizontalDragEnd: _dragEnd,
        onHorizontalDragCancel: _dragCancel,
        child: MornyeTabletSidebar(
          destinations: widget.destinations,
          selected: widget.selected,
          onSelected: (tab) => _picked(() => widget.onSelected(tab)),
          onSearch: () => _picked(widget.onSearch),
          links: widget.libraryLinks,
          onOpenLink: (id) => _picked(() => widget.onOpenLibraryLink(id)),
          onOpenPin: (pin) => _picked(() => widget.onOpenPin(pin)),
          onClose: _toggle,
        ),
      ),
    );
    final pick = _pick;
    final content = MornyePickBarContent.maybeOf(context);
    return AnimatedBuilder(
      animation: Listenable.merge([_open, pick?.motion.tabs]),
      child: widget.child,
      builder: (context, child) {
        final open = _open.value.clamp(0.0, 1.0);
        // Keep the gesture alive if the finger reaches the edge before
        // it lifts. It can still reverse or get interrupted.
        final presented = open > 0 || _dragging;
        final width = MornyeTabletFrame.sidebarWidth + sides;
        final start = beside ? width * open : 0.0;
        // The tabs go as the sidebar comes, well before it is all there.
        final tabs = (1 - open * 2.5).clamp(0.0, 1.0);
        // Picking takes the middle of their row; on a row of their own they
        // rest as the page's other controls do.
        final unpicked = pick?.motion.tabs.value ?? 1.0;
        final tabOpacity =
            tabs * (sharesRow ? unpicked : lerpDouble(0.3, 1, unpicked)!);
        final picking = pick?.picking ?? false;
        final besideNow = beside && _open.value > 0;
        var page = media.copyWith(
          size: Size(media.size.width - start, media.size.height),
        );
        if (besideNow) {
          page = page
              .removePadding(removeLeft: !rtl, removeRight: rtl)
              .removeViewPadding(removeLeft: !rtl, removeRight: rtl);
        }
        final inset = beside
            ? lerpDouble(MornyeTabletTabBar.extent, 0, open)!
            : MornyeTabletTabBar.extent;
        if (!sharesRow) {
          page = page.copyWith(
            padding: page.padding.copyWith(top: page.padding.top + inset),
            viewPadding: page.viewPadding.copyWith(
              top: page.viewPadding.top + inset,
            ),
          );
        }
        final underTabs = sharesRow && !(beside && _shown);
        return Stack(
          children: [
            PositionedDirectional(
              start: start,
              end: 0,
              top: 0,
              bottom: 0,
              child: MediaQuery(
                data: page,
                child: MornyeTabletScope(
                  width: media.size.width,
                  barWidth: underTabs ? barWidth : null,
                  rootInset: sharesRow ? inset : 0,
                  besideSidebar: beside && _shown,
                  child: Theme(
                    data: underTabs ? besideTabs : theme,
                    child: child!,
                  ),
                ),
              ),
            ),
            PositionedDirectional(
              start: start,
              end: 0,
              top: media.padding.top + MornyeTabletTabBar.top,
              height: MornyeTabletTabBar.height,
              child: Offstage(
                offstage: tabOpacity == 0,
                child: IgnorePointer(
                  ignoring: tabs < 1 || picking,
                  child: Center(
                    child: Opacity(
                      opacity: tabOpacity,
                      child: Transform.scale(
                        scale: lerpDouble(0.9, 1, tabs)!,
                        child: bar,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (pick != null && content?.bar != null)
              PositionedDirectional(
                start: start,
                end: 0,
                top: 0,
                child: MediaQuery(
                  data: page,
                  child: MornyePickTitleBar(
                    motion: pick.motion,
                    picking: picking,
                    covers: content!.coversTop,
                    child: const MornyePickBarHost(),
                  ),
                ),
              ),
            if (!beside && presented)
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTap: () => _show(false),
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.28 * open),
                  ),
                ),
              ),
            if (presented)
              PositionedDirectional(
                start: width * (open - 1),
                top: 0,
                bottom: 0,
                width: width,
                child: sidebar,
              ),
          ],
        );
      },
    );
  }
}

/// The tabs of a Mornye tablet: a glass capsule in the middle of the page's
/// top row with the sidebar's button, the tabs by name and Search as its
/// glass. The chosen one lies on a lighter pill that travels to it.
class MornyeTabletTabBar extends StatelessWidget {
  const MornyeTabletTabBar({
    super.key,
    required this.destinations,
    required this.selected,
    required this.onSelected,
    required this.onSearch,
    required this.onSidebar,
    required this.blurEnabled,
  });

  static const double height = 44;

  /// Under the status bar, which centers it on a toolbar's row.
  static const double top = (kToolbarHeight - height) / 2;

  /// What it takes from a tab's own page.
  static const double extent = top + height;

  static const double _inset = 5;
  static const double _glyph = 48;
  static const double _labelSide = 15;

  final List<DesktopDestination> destinations;
  final ShellTab selected;
  final ValueChanged<ShellTab> onSelected;
  final VoidCallback onSearch;
  final VoidCallback onSidebar;
  final bool blurEnabled;

  static TextStyle _style(BuildContext context) => Theme.of(context)
      .textTheme
      .titleSmall!
      .copyWith(fontSize: 16, height: 1.2, fontWeight: FontWeight.w600);

  static Iterable<DesktopDestination> _named(
    List<DesktopDestination> destinations,
  ) => destinations.where(
    (destination) =>
        destination.tab != ShellTab.search &&
        destination.tab != ShellTab.settings,
  );

  static List<double> _widths(
    BuildContext context,
    List<DesktopDestination> destinations,
  ) {
    final style = _style(context);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: _scaler(context),
      maxLines: 1,
    );
    final widths = [
      for (final destination in _named(destinations))
        (painter
                  ..text = TextSpan(text: destination.label, style: style)
                  ..layout())
                .width
                .ceilToDouble() +
            2 * _labelSide,
    ];
    painter.dispose();
    return widths;
  }

  /// Names grow with the text size as far as the row has height for them.
  static TextScaler _scaler(BuildContext context) =>
      MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);

  /// The capsule's width: its names, or the window where they are too long.
  static double widthOf(
    BuildContext context,
    List<DesktopDestination> destinations,
  ) => math.min(
    _widths(context, destinations).fold(0.0, (sum, width) => sum + width) +
        2 * _glyph +
        2 * _inset,
    MediaQuery.widthOf(context) - 2 * (kToolbarHeight + 12),
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final named = _named(destinations).toList();
    final widths = _widths(context, destinations);
    final names = widths.fold(0.0, (sum, width) => sum + width);
    final search = destinations
        .where((destination) => destination.tab == ShellTab.search)
        .firstOrNull;
    final chosen = named.indexWhere((place) => place.tab == selected);
    var pillStart = _glyph;
    for (var index = 0; index < chosen; index++) {
      pillStart += widths[index];
    }
    final onSearchTab = selected == ShellTab.search;
    if (onSearchTab) pillStart = _glyph + names;
    final pillWidth = onSearchTab
        ? _glyph
        : chosen < 0
        ? 0.0
        : widths[chosen];
    final motion = AppMotion.spatial(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
      mornye: MornyeMotion.snappy,
    );
    final fade = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final quiet = scheme.onSurface.withValues(alpha: 0.62);
    final style = _style(context);

    Widget place({
      required double width,
      required String label,
      required bool chosen,
      required VoidCallback onTap,
      required Widget child,
      Key? key,
    }) => Semantics(
      container: true,
      button: true,
      selected: chosen,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: width,
          height: height,
          child: Center(child: child),
        ),
      ),
    );

    final row = SizedBox(
      width: names + 2 * _glyph,
      height: height,
      child: Stack(
        children: [
          AnimatedPositionedDirectional(
            duration: motion.duration,
            curve: motion.curve,
            start: pillStart,
            width: pillWidth,
            top: _inset,
            bottom: _inset,
            child: DecoratedBox(
              decoration: ShapeDecoration(
                shape: const StadiumBorder(),
                color: scheme.onSurface.withValues(
                  alpha: scheme.brightness == Brightness.dark ? 0.15 : 0.09,
                ),
              ),
            ),
          ),
          Row(
            children: [
              place(
                key: const ValueKey('mornye-tablet-sidebar'),
                width: _glyph,
                label: context.l10n.desktopShortcutToggleSidebar,
                chosen: false,
                onTap: onSidebar,
                child: AppIcon(
                  CupertinoIcons.sidebar_left,
                  size: 22,
                  color: quiet,
                ),
              ),
              for (final (index, destination) in named.indexed)
                place(
                  key: ValueKey('mornye-tablet-${destination.tab.name}'),
                  width: widths[index],
                  label: destination.label,
                  chosen: destination.tab == selected,
                  onTap: () => onSelected(destination.tab),
                  child: _Counted(
                    count: destination.watchCount,
                    child: AnimatedDefaultTextStyle(
                      duration: fade.duration,
                      curve: fade.curve,
                      style: style.copyWith(
                        color: destination.tab == selected
                            ? scheme.onSurface
                            : quiet,
                      ),
                      child: Text(
                        destination.label,
                        textScaler: _scaler(context),
                        maxLines: 1,
                        softWrap: false,
                      ),
                    ),
                  ),
                ),
              if (search != null)
                place(
                  key: const ValueKey('mornye-tablet-search'),
                  width: _glyph,
                  label: search.label,
                  chosen: onSearchTab,
                  onTap: onSearch,
                  child: AppIcon(
                    search.icon,
                    size: 21,
                    color: onSearchTab ? scheme.onSurface : quiet,
                  ),
                ),
            ],
          ),
        ],
      ),
    );
    return MornyeGlassPress(
      radius: height / 2,
      child: SizedBox(
        width: widthOf(context, destinations),
        height: height,
        child: MornyeGlass.navigation(
          radius: height / 2,
          blurEnabled: blurEnabled,
          tintOpacity: MornyeTheme.navigationOpacity(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: _inset),
            // Long names in a narrow window shrink together.
            child: FittedBox(fit: BoxFit.scaleDown, child: row),
          ),
        ),
      ),
    );
  }
}

/// A dot beside a tab's name while its page has something waiting.
class _Counted extends ConsumerWidget {
  const _Counted({required this.count, required this.child});

  final int Function(WidgetRef)? count;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if ((count?.call(ref) ?? 0) == 0) return child;
    return Stack(
      clipBehavior: Clip.none,
      children: [
        child,
        PositionedDirectional(
          end: -8,
          top: 1,
          child: DecoratedBox(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: Theme.of(context).colorScheme.primary,
            ),
            child: const SizedBox.square(dimension: 6),
          ),
        ),
      ],
    );
  }
}

/// The sidebar of a Mornye tablet: Search and the tabs, then the Library's
/// pins and pages and the playlists under headings that fold, over the
/// listener's own row. Every icon has the accent, and the open row a pill
/// rather than a color, as in the system's own music app.
class MornyeTabletSidebar extends ConsumerWidget {
  const MornyeTabletSidebar({
    super.key,
    required this.destinations,
    required this.selected,
    required this.onSelected,
    required this.onSearch,
    required this.links,
    required this.onOpenLink,
    required this.onOpenPin,
    required this.onClose,
  });

  final List<DesktopDestination> destinations;
  final ShellTab selected;
  final ValueChanged<ShellTab> onSelected;
  final VoidCallback onSearch;
  final List<DesktopSidebarLink> links;
  final ValueChanged<String> onOpenLink;
  final ValueChanged<HomePin> onOpenPin;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final playlists = ref.watch(desktopSidebarPlaylistsProvider);
    final pins = ref.watch(homePinsProvider);
    final insets = MediaQuery.paddingOf(context);
    final list = ListenableBuilder(
      listenable: Listenable.merge([desktopSidebarLink, mornyeTabletFolded]),
      builder: (context, _) {
        final open = selected == ShellTab.library
            ? desktopSidebarLink.value ?? links.firstOrNull?.id
            : null;
        final folded = mornyeTabletFolded.value;
        Widget linkRow(DesktopSidebarLink link) => _TabletRow(
          key: ValueKey('mornye-tablet-link-${link.id}'),
          leading: _TabletRow.glyph(link.icon),
          label: link.label,
          watchCount: link.watchCount,
          selected: link.id == open,
          onTap: () => onOpenLink(link.id),
        );
        Widget pinRow(HomePin pin) => Consumer(
          key: ValueKey('mornye-tablet-pin-${pin.key}'),
          builder: (context, ref, _) {
            final row = homePinRow(context, ref, pin, _TabletRow.coverSide);
            return GestureDetector(
              onLongPressStart: (details) {
                HapticFeedback.mediumImpact();
                unawaited(
                  showHomePinMenu(context, ref, pin, details.globalPosition),
                );
              },
              child: _TabletRow(
                leading: row.cover,
                label: row.title,
                indent: _TabletRow.pinIndent,
                selected: DesktopSidebarLink.pinId(pin.key) == open,
                onTap: () => onOpenPin(pin),
              ),
            );
          },
        );
        final pinsFolded = folded.contains('pins');
        final rows = <Widget>[
          for (final tab in [
            ShellTab.search,
            ShellTab.home,
            ShellTab.radio,
            ShellTab.repository,
          ])
            for (final place in destinations.where((place) => place.tab == tab))
              _TabletRow(
                key: ValueKey('mornye-tablet-row-${tab.name}'),
                leading: _TabletRow.glyph(place.icon),
                label: place.label,
                watchCount: place.watchCount,
                selected: tab == selected,
                onTap: tab == ShellTab.search
                    ? onSearch
                    : () => onSelected(tab),
              ),
          _TabletHeading(id: 'library', label: l10n.navLibrary),
          if (!folded.contains('library')) ...[
            if (pins.isNotEmpty) ...[
              _TabletRow(
                key: const ValueKey('mornye-tablet-pins'),
                leading: _TabletRow.glyph(CupertinoIcons.pin),
                label: l10n.homePinned,
                folded: pinsFolded,
                onTap: () {
                  HapticFeedback.selectionClick();
                  _toggleGroup('pins');
                },
              ),
              if (!pinsFolded)
                for (final pin in pins) pinRow(pin),
            ],
            for (final link in links) linkRow(link),
          ],
          _TabletHeading(id: 'playlists', label: l10n.searchPlaylists),
          if (!folded.contains('playlists')) ...[
            linkRow(
              DesktopSidebarLink(
                id: DesktopSidebarLink.allPlaylistsId,
                icon: CupertinoIcons.square_grid_2x2,
                label: l10n.desktopAllPlaylists,
              ),
            ),
            linkRow(
              DesktopSidebarLink(
                id: DesktopSidebarLink.lovedId,
                icon: CupertinoIcons.star,
                label: l10n.collectionLoved,
              ),
            ),
          ],
        ];
        final shown = folded.contains('playlists')
            ? const <UserPlaylistCollection>[]
            : playlists;
        return ListView.builder(
          key: const PageStorageKey('mornye-tablet-sidebar'),
          padding: EdgeInsets.only(
            bottom: _TabletAccountRow.height + 24 + insets.bottom,
          ),
          itemCount: rows.length + shown.length,
          itemBuilder: (context, index) {
            if (index < rows.length) return rows[index];
            final playlist = shown[index - rows.length];
            final id = DesktopSidebarLink.playlistId(playlist.id);
            return GestureDetector(
              onLongPressStart: (details) {
                HapticFeedback.mediumImpact();
                showSidebarPlaylistMenu(
                  context,
                  ref,
                  playlist,
                  details.globalPosition,
                  onOpen: () => onOpenLink(id),
                  onDeleted: () {
                    if (desktopSidebarLink.value == id) {
                      onOpenLink(DesktopSidebarLink.allPlaylistsId);
                    }
                  },
                );
              },
              child: linkRow(
                DesktopSidebarLink(
                  id: id,
                  icon: CupertinoIcons.music_note_list,
                  label: playlist.name,
                ),
              ),
            );
          },
        );
      },
    );
    return _PanelColor(
      builder: (context, color, child) => DecoratedBox(
        decoration: BoxDecoration(
          color: color,
          border: BorderDirectional(
            end: BorderSide(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.1),
              width: 0.5,
            ),
          ),
        ),
        child: child,
      ),
      child: Material(
        type: MaterialType.transparency,
        child: SafeArea(
          bottom: false,
          right: Directionality.of(context) == TextDirection.rtl,
          left: Directionality.of(context) == TextDirection.ltr,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: kToolbarHeight + 6,
                child: Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 10),
                    child: MornyeGlassPress(
                      radius: 22,
                      child: Semantics(
                        button: true,
                        label: l10n.desktopShortcutToggleSidebar,
                        excludeSemantics: true,
                        child: GestureDetector(
                          key: const ValueKey('mornye-tablet-tabs'),
                          behavior: HitTestBehavior.opaque,
                          onTap: onClose,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: theme.colorScheme.onSurface.withValues(
                                alpha: 0.08,
                              ),
                            ),
                            child: const SizedBox.square(
                              dimension: 44,
                              child: Center(child: _TabsOnTopGlyph()),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              Expanded(
                child: Stack(
                  children: [
                    Positioned.fill(child: list),
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: _TabletAccountRow(bottom: insets.bottom),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Builds with the sidebar's color, which follows the page's cover.
class _PanelColor extends StatelessWidget {
  const _PanelColor({required this.builder, required this.child});

  final Widget Function(BuildContext context, Color color, Widget? child)
  builder;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fade = DesktopSidebar.tintCrossFade(context);
    final brightness = Theme.of(context).brightness;
    return ValueListenableBuilder<Color?>(
      valueListenable: ShellNavigationService.chromeSurface,
      child: child,
      builder: (context, tint, child) {
        // A dark page would only turn a light panel gray.
        final suits =
            tint != null &&
            ThemeData.estimateBrightnessForColor(tint) == brightness;
        return TweenAnimationBuilder<Color?>(
          tween: ColorTween(
            end: DesktopSidebar.panelColor(context, suits ? tint : null),
          ),
          duration: fade.duration,
          curve: fade.curve,
          child: child,
          builder: (context, color, child) => builder(context, color!, child),
        );
      },
    );
  }
}

/// The listener's picture and name under the sidebar's rows, which pass away
/// behind it. It opens Settings, as the avatar on a page without the sidebar.
class _TabletAccountRow extends ConsumerWidget {
  const _TabletAccountRow({required this.bottom});

  static const double height = 48;

  /// The screen's own inset under the row.
  final double bottom;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final profile = ref.watch(desktopSidebarProfileProvider);
    final name = profile?.name.trim() ?? '';
    return _PanelColor(
      builder: (context, color, child) => DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [color.withValues(alpha: 0), color],
            stops: const [0, 0.4],
          ),
        ),
        child: child,
      ),
      child: Padding(
        padding: EdgeInsets.only(top: 24, bottom: math.max(bottom, 10)),
        child: Semantics(
          button: true,
          label: name.isEmpty
              ? l10n.settingsTitle
              : '$name, ${l10n.settingsTitle}',
          excludeSemantics: true,
          child: InkWell(
            key: const ValueKey('mornye-tablet-account'),
            splashFactory: NoSplash.splashFactory,
            highlightColor: Colors.transparent,
            hoverColor: Colors.transparent,
            onTap: () => ShellNavigationService.requestTab(ShellTab.settings),
            child: SizedBox(
              height: height,
              child: Row(
                children: [
                  const SizedBox(width: 32),
                  // The disc behind an initial would vanish on the sidebar.
                  Theme(
                    data: theme.copyWith(
                      colorScheme: theme.colorScheme.copyWith(
                        primaryContainer: theme.colorScheme.onSurface
                            .withValues(alpha: 0.12),
                      ),
                    ),
                    child: ProfileAvatar(
                      name: name,
                      photoPath: profile?.photoPath,
                      size: _TabletRow.coverSide,
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      name.isEmpty ? l10n.settingsTitle : name,
                      style: theme.textTheme.bodyLarge?.copyWith(fontSize: 17),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 16),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A window with its tabs at the top, which the sidebar turns back into.
class _TabsOnTopGlyph extends StatelessWidget {
  const _TabsOnTopGlyph();

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(23, 18),
    painter: _TabsOnTopPainter(Theme.of(context).colorScheme.onSurface),
  );
}

class _TabsOnTopPainter extends CustomPainter {
  const _TabsOnTopPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        (Offset.zero & size).deflate(0.9),
        const Radius.circular(4),
      ),
      line,
    );
    canvas.drawLine(
      Offset(size.width * 0.32, 5),
      Offset(size.width * 0.68, 5),
      line,
    );
  }

  @override
  bool shouldRepaint(_TabsOnTopPainter oldDelegate) =>
      color != oldDelegate.color;
}

/// A heading of the sidebar, which folds the rows under it.
class _TabletHeading extends StatelessWidget {
  const _TabletHeading({required this.id, required this.label});

  final String id;
  final String label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final folded = mornyeTabletFolded.value.contains(id);
    return Semantics(
      header: true,
      button: true,
      expanded: !folded,
      label: label,
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('mornye-tablet-heading-$id'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          HapticFeedback.selectionClick();
          _toggleGroup(id);
        },
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(34, 9, 31, 0),
          child: SizedBox(
            height: 44,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    label,
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      fontSize: 17,
                      color: scheme.onSurface.withValues(alpha: 0.55),
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                _FoldChevron(folded: folded),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The arrow of a group, which points at its rows while they are out.
class _FoldChevron extends StatelessWidget {
  const _FoldChevron({required this.folded});

  final bool folded;

  @override
  Widget build(BuildContext context) {
    final turn = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return AnimatedRotation(
      turns: folded ? (rtl ? 0.25 : -0.25) : 0,
      duration: turn.duration,
      curve: turn.curve,
      child: AppIcon(
        CupertinoIcons.chevron_down,
        size: 14,
        color: Theme.of(context).colorScheme.onSurface.withValues(alpha: 0.45),
      ),
    );
  }
}

class _TabletRow extends ConsumerWidget {
  const _TabletRow({
    super.key,
    required this.leading,
    required this.label,
    this.selected = false,
    required this.onTap,
    this.watchCount,
    this.indent = 0,
    this.folded,
  });

  static const double coverSide = 28;

  /// How far a pin stands in from the row it folds under.
  static const double pinIndent = 14;

  static Widget glyph(IconData icon) => Builder(
    builder: (context) => Center(
      child: AppIcon(
        icon,
        size: 22,
        color: Theme.of(context).colorScheme.primary,
      ),
    ),
  );

  /// The row's glyph or cover, [coverSide] wide.
  final Widget leading;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final int Function(WidgetRef)? watchCount;
  final double indent;

  /// Whether the rows this one leads are away; null for a page's row.
  final bool? folded;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scheme = Theme.of(context).colorScheme;
    final count = watchCount?.call(ref) ?? 0;
    final fill = scheme.onSurface.withValues(
      alpha: scheme.brightness == Brightness.dark ? 0.12 : 0.08,
    );
    return Semantics(
      button: true,
      selected: selected,
      expanded: switch (folded) {
        null => null,
        final folded => !folded,
      },
      label: count == 0 ? label : '$label, $count',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: InkWell(
          customBorder: const StadiumBorder(),
          splashFactory: NoSplash.splashFactory,
          highlightColor: fill.withValues(alpha: fill.a * 0.6),
          hoverColor: Colors.transparent,
          onTap: onTap,
          child: Ink(
            decoration: ShapeDecoration(
              shape: const StadiumBorder(),
              color: selected ? fill : null,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 44),
              child: Row(
                children: [
                  SizedBox(width: 16 + indent),
                  SizedBox.square(dimension: coverSide, child: leading),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      label,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        fontSize: 17,
                        height: 1.2,
                        color: scheme.onSurface,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (count > 0)
                    Text(
                      '$count',
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: scheme.onSurface.withValues(alpha: 0.55),
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  if (folded case final folded?) _FoldChevron(folded: folded),
                  const SizedBox(width: 15),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
