import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_part_scope.dart';
import 'package:mornye/widgets/settings_reveal_group.dart';

/// A Settings page's [slivers]: under a header of their own, or as they are
/// inside a place ([SettingsPartScope]).
class SettingsPageFrame extends StatelessWidget {
  const SettingsPageFrame({
    super.key,
    required this.title,
    this.actions,
    this.controller,
    required this.slivers,
  });

  final String title;
  final List<Widget>? actions;
  final ScrollController? controller;
  final List<Widget> slivers;

  /// Whether a search can lift rows out of [sliver]: a group, or a builder,
  /// which on these pages builds one.
  static bool _hasRows(Widget sliver) => switch (sliver) {
    SliverToBoxAdapter(:final child) =>
      child is SettingsGroup ||
          child is SettingsRevealGroup ||
          child is SettingsMovingGroup ||
          (child is SettingsRevealSlot && child.hasRows) ||
          child is Consumer ||
          child is ListenableBuilder,
    SliverPadding(:final child?) => _hasRows(child),
    _ => false,
  };

  /// The [slivers] up to the group at [count], or all of them.
  List<Widget> _upTo(int? count) {
    if (count == null) return slivers;
    var left = count;
    return slivers.takeWhile((sliver) {
      if (left == 0) return false;
      // A title is light and comes with the rows under it.
      final title =
          sliver is SliverToBoxAdapter && sliver.child is SettingsSectionHeader;
      if (!title) left--;
      return true;
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    if (SettingsPartScope.maybeOf(context) case final part?) {
      if (part.groups case final groups? when part.only == null) {
        return ValueListenableBuilder(
          valueListenable: groups,
          builder: (_, count, _) => SliverMainAxisGroup(slivers: _upTo(count)),
        );
      }
      return SliverMainAxisGroup(
        slivers: part.only == null
            ? slivers
            : [
                for (final sliver in slivers)
                  if (_hasRows(sliver)) sliver,
              ],
      );
    }
    return Scaffold(
      body: CustomScrollView(
        controller: controller,
        slivers: [
          AppSliverHeader.page(title: title, actions: actions),
          ...slivers,
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }
}
