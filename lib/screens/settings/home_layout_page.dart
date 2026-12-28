import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/home_layout.dart';
import 'package:mornye/providers/music_player_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/home_sections.dart';
import 'package:mornye/utils/nav_bar_inset.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_sliver_header.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/reorder_lift.dart' show DragHandleArea;
import 'package:mornye/widgets/reorderable_priority_item.dart';
import 'package:mornye/widgets/settings_form.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_previews.dart';
import 'package:mornye/widgets/settings_previews_appearance.dart';
import 'package:mornye/widgets/sliver_layout_info_builder.dart';

/// Brings back Home as it ships, once the person says so.
Future<void> confirmHomeReset(BuildContext context, WidgetRef ref) async {
  final l10n = context.l10n;
  final confirmed = await showAppDialog<bool>(
    context: context,
    builder: (context) => AppAlertDialog(
      title: Text(l10n.homeReset),
      // Mornye's Home has no Shortcuts to bring back.
      content: Text(
        context.isMornye
            ? l10n.homeResetMessageNoShortcuts
            : l10n.homeResetMessage,
      ),
      actions: [
        AppDialogAction(
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.dialogCancel),
        ),
        AppDialogAction(
          isDestructive: true,
          onPressed: () => Navigator.pop(context, true),
          child: Text(l10n.libraryFilterReset),
        ),
      ],
    ),
  );
  if (confirmed == true) {
    ref.read(settingsProvider.notifier).resetHomeLayout();
  }
}

/// Where the person arranges Home: which sections show and in what order.
/// Every change applies at once. The Material Home folds into the same list
/// by itself; Settings, the Mornye style and TV open this page.
class HomeLayoutPage extends ConsumerWidget {
  const HomeLayoutPage({super.key});

  /// Moves a section among the ones listed.
  void _reorder(WidgetRef ref, HomeArrangement home, int from, int to) {
    final layout = ref.read(settingsProvider).homeLayout;
    final listed = home.listed(layout);
    listed.insert(to, listed.removeAt(from));
    ref
        .read(settingsProvider.notifier)
        .setHomeLayout(home.arranged(layout, listed));
  }

  // Home and the hold menu open the page too, not only Settings.
  @override
  Widget build(BuildContext context, WidgetRef ref) => MornyeSettingsTheme(
    child: Consumer(builder: (context, ref, _) => _page(context, ref)),
  );

  Widget _page(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final mornye = context.isMornye;
    // Visibility belongs to each row. Only the order, the available sections
    // and the Top Picks, which take Continue listening in, change the list.
    final (radio, _, _) = ref.watch(
      settingsProvider.select(
        (s) => (
          s.showRadioTab,
          s.homeLayout.order,
          s.homeLayout.shows(HomeSection.mixes),
        ),
      ),
    );
    final home = HomeArrangement(
      mornye: mornye,
      stage: materialRefreshedLayout(context),
      player: ref.watch(playerUiEnabledProvider),
      radio: radio,
    );
    final computer = home.keepsShortcuts;
    final sections = home.listed(ref.read(settingsProvider).homeLayout);
    final side = wideListInset(context);
    final form = MornyeSettingsForm.of(context);
    _SectionRow row(HomeSection section, {int? index}) => _SectionRow(
      key: ValueKey(section),
      section: section,
      form: form,
      index: index,
      first: index == null || index == 0,
      last: index == null || index == sections.length - 1,
      icon: homeSectionIcon(section, stage: home.stage),
      title: homeSectionName(l10n, section, stage: home.stage),
      subtitle: homeSectionAbout(
        l10n,
        section,
        pinsApart: home.available(HomeSection.pins),
        stage: home.stage,
      ),
    );
    // The reorderable list asks for its rows again on pointer down and drag
    // updates. Reuse them until the page supplies a new order or layout.
    final rows = List<_SectionRow?>.filled(sections.length, null);
    final list = SliverReorderableList(
      proxyDecorator: priorityDragProxy(context),
      onReorderStart: priorityPickUpTick(context),
      itemCount: sections.length,
      onReorderItem: (from, to) => _reorder(ref, home, from, to),
      itemBuilder: (context, index) =>
          rows[index] ??= row(sections[index], index: index),
    );
    return Scaffold(
      body: CustomScrollView(
        slivers: [
          AppSliverHeader.page(title: l10n.homeEdit),
          if (form)
            // The form sets the hint and the rows on its control column.
            SliverLayoutInfoBuilder<double>(
              select: (constraints) => constraints.crossAxisExtent,
              builder: (context, width) {
                final column = settingsFormColumn(width);
                return SliverPadding(
                  padding: EdgeInsetsDirectional.only(
                    start: column.controls,
                    end: column.right,
                  ),
                  sliver: SliverMainAxisGroup(
                    slivers: [
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 8),
                          child: Text(
                            l10n.homeEditHint,
                            style: theme.textTheme.bodyMedium,
                          ),
                        ),
                      ),
                      list,
                    ],
                  ),
                );
              },
            )
          else ...[
            // A phone shows Home as the rows below arrange it.
            if (materialPhoneLayout(context))
              SliverToBoxAdapter(
                child: SettingsGroup(
                  connected: true,
                  children: [_HomeLayoutPreview(sections: sections)],
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: EdgeInsets.fromLTRB(32 + side, 8, 32 + side, 16),
                child: Text(
                  l10n.homeEditHint,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
            if (computer)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(16 + side, 0, 16 + side, 16),
                  child: row(HomeSection.shortcuts),
                ),
              ),
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: 16 + side),
              sliver: list,
            ),
          ],
          const SliverToBoxAdapter(child: SizedBox(height: 16)),
          SliverToBoxAdapter(
            child: SettingsGroup(
              children: [
                SettingsItem(
                  key: const ValueKey('home-reset'),
                  icon: Icons.restart_alt,
                  iconColor: theme.colorScheme.error,
                  title: l10n.homeReset,
                  titleColor: theme.colorScheme.error,
                  // An action, not a way to another page: no chevron.
                  trailing: const SizedBox.shrink(),
                  onTap: () => confirmHomeReset(context, ref),
                  showDivider: false,
                ),
              ],
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 32)),
          const NavBarSliverSpacer(),
        ],
      ),
    );
  }
}

/// Home in small, following the order and the switches of the rows below.
/// It alone rebuilds when a switch changes.
class _HomeLayoutPreview extends ConsumerWidget {
  const _HomeLayoutPreview({required this.sections});

  /// The sections listed, in order.
  final List<HomeSection> sections;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = ref.watch(
      settingsProvider.select(
        (s) => sections.fold<int>(
          0,
          (mask, section) =>
              s.homeShows(section) ? mask | 1 << section.index : mask,
        ),
      ),
    );
    return SettingsPreviewRow(
      height: 128,
      child: HomePreview(
        order: sections,
        shows: (section) => shown & 1 << section.index != 0,
      ),
    );
  }
}

/// A section as one row of the connected list: its switch, and a handle to
/// drag it by. A long press anywhere on the row drags it too. In the
/// desktop form it is a checkbox row with a small handle.
class _SectionRow extends ConsumerWidget {
  const _SectionRow({
    super.key,
    required this.section,
    required this.form,
    required this.index,
    required this.first,
    required this.last,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final HomeSection section;

  /// Passed in, since the drag proxy builds outside the form's scope.
  final bool form;

  /// Its place in the list, or null for a row that keeps its place.
  final int? index;
  final bool first;
  final bool last;
  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final shown = ref.watch(
      settingsProvider.select((s) => s.homeShows(section)),
    );
    void onShown(bool visible) => ref
        .read(settingsProvider.notifier)
        .setHomeSectionVisible(section, visible);

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final index = this.index;
    if (form && index != null) {
      // The handle sits on the title's line, as in the priority lists.
      return Row(
        crossAxisAlignment: CrossAxisAlignment.baseline,
        textBaseline: TextBaseline.alphabetic,
        children: [
          Expanded(
            child: SettingsFormCheckRow(
              title: title,
              note: subtitle,
              value: shown,
              onChanged: onShown,
            ),
          ),
          const SizedBox(width: 8),
          ReorderableDragStartListener(
            index: index,
            child: MouseRegion(
              cursor: SystemMouseCursors.grab,
              child: SizedBox.square(
                dimension: 22,
                child: Center(
                  child: AppIcon.adaptive(
                    Icons.drag_handle,
                    size: 14,
                    color: colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ],
      );
    }
    // A hidden section reads as set aside.
    final onRow = shown ? colorScheme.onSurface : colorScheme.onSurfaceVariant;
    return Padding(
      padding: EdgeInsets.only(bottom: priorityRowGap(context, last: last)),
      child: Material(
        color: MornyeSettingsTheme.desktopList(context)
            ? MornyeSettingsTheme.desktopGroupColor(context)
            : settingsGroupColor(context),
        borderRadius: priorityRowRadius(context, first: first, last: last),
        clipBehavior: Clip.antiAlias,
        child: _lined(
          context,
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 10, 4, 10),
            child: Row(
              children: [
                if (!context.isMornye) ...[
                  // A phone keeps the glyphs plain; the switch shows the state.
                  AppIcon(
                    icon,
                    color:
                        shown &&
                            (isDesktopPlatform ||
                                MediaQuery.navigationModeOf(context) ==
                                    NavigationMode.directional ||
                                MediaQuery.sizeOf(context).shortestSide >= 600)
                        ? colorScheme.primary
                        : colorScheme.onSurfaceVariant,
                  ),
                  const SizedBox(width: 16),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyLarge?.copyWith(
                          color: onRow,
                          fontWeight: context.isMornye ? null : FontWeight.w500,
                        ),
                      ),
                      Text(
                        subtitle,
                        // The longest descriptions take three lines on a phone.
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AppSwitch(
                  value: shown,
                  semanticLabel: title,
                  onChanged: onShown,
                ),
                // Without a handle the switch keeps its place in the column.
                if (index == null)
                  const SizedBox(width: 48)
                else
                  DragHandleArea(
                    index: index,
                    child: SizedBox.square(
                      dimension: 48,
                      child: Icon(
                        context.adaptiveIcon(Icons.drag_handle),
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// [row], dragged by a long press, over the line of Mornye's group.
  Widget _lined(BuildContext context, Widget row) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (index case final index?)
        DragHandleArea.held(index: index, child: row)
      else
        row,
      priorityRowLine(context, last: last),
    ],
  );
}
