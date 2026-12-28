import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// What a Mornye tablet's pages know of the tabs or sidebar around them.
class MornyeTabletScope extends InheritedWidget {
  const MornyeTabletScope({
    super.key,
    required this.width,
    required this.barWidth,
    required this.rootInset,
    required this.besideSidebar,
    required super.child,
  });

  /// The width of the page and the sidebar together.
  final double width;

  /// How wide the tabs lie in the middle of the page's top row, or null
  /// while the sidebar has them or the page starts under them.
  final double? barWidth;

  /// The height a tab's own page leaves under the status bar for the tabs,
  /// where a toolbar would share their row.
  final double rootInset;

  /// Whether the sidebar stands beside the page.
  final bool besideSidebar;

  static const _besideTitle = 12.0;

  static MornyeTabletScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MornyeTabletScope>();

  /// Whether the page stands beside the sidebar that opened it.
  static bool besideSidebarOf(BuildContext context) =>
      maybeOf(context)?.besideSidebar ?? false;

  /// Whether the tabs lie over the middle of the page's top row, which moves
  /// a toolbar's title to its start.
  static bool underTabsOf(BuildContext context) =>
      maybeOf(context)?.barWidth != null;

  /// The room a toolbar's title keeps free at its end: [end], or as much as
  /// the tabs in the middle of the row take.
  static double titleEnd(BuildContext context, double end) {
    final bar = maybeOf(context)?.barWidth;
    if (bar == null) return end;
    return math.max(
      end,
      (MediaQuery.widthOf(context) + bar) / 2 + _besideTitle,
    );
  }

  /// Keeps a toolbar's [title] between the back button and the tabs.
  static Widget besideTabs(BuildContext context, Widget title) {
    final bar = maybeOf(context)?.barWidth;
    if (bar == null) return title;
    final room =
        (MediaQuery.widthOf(context) - bar) / 2 -
        (kToolbarHeight + 8 + NavigationToolbar.kMiddleSpacing + _besideTitle);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: math.max(0, room)),
      child: title,
    );
  }

  /// The same around a pane of the page, whose toolbar meets the tabs only
  /// if it is [underTabs].
  MornyeTabletScope pane({required bool underTabs, required Widget child}) =>
      MornyeTabletScope(
        width: width,
        barWidth: underTabs ? barWidth : null,
        rootInset: rootInset,
        besideSidebar: besideSidebar,
        child: child,
      );

  @override
  bool updateShouldNotify(MornyeTabletScope oldWidget) =>
      width != oldWidget.width ||
      barWidth != oldWidget.barWidth ||
      rootInset != oldWidget.rootInset ||
      besideSidebar != oldWidget.besideSidebar;
}

/// Leaves a tab's own page the height of the tabs over it. The pages opened
/// from it have their toolbar on the tabs' row instead.
class MornyeTabletRoot extends StatelessWidget {
  const MornyeTabletRoot({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final inset = MornyeTabletScope.maybeOf(context)?.rootInset ?? 0;
    final media = MediaQuery.of(context);
    // The same tree on every device, so a window that grows keeps its pages.
    return MediaQuery(
      data: inset == 0
          ? media
          : media.copyWith(
              padding: media.padding.copyWith(top: media.padding.top + inset),
              viewPadding: media.viewPadding.copyWith(
                top: media.viewPadding.top + inset,
              ),
            ),
      child: child,
    );
  }
}
