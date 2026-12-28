import 'dart:math' as math;

import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/runtime_profile_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/mornye_chrome.dart';
import 'package:mornye/widgets/mornye_context_menu.dart';
import 'package:mornye/widgets/mornye_glass_press.dart';
import 'package:mornye/widgets/mornye_pick_motion.dart';
import 'package:mornye/widgets/selection_action_button.dart';

/// Whether picking items turns the page's toolbar and the tab bar into the
/// controls that act on them: Mornye on a phone or tablet.
bool mornyePicksInChrome(BuildContext context) =>
    context.isMornye && !isDesktopPlatform;

/// The part of the chrome a selection bar is built in.
enum MornyePickPlace { top, bar, pill }

/// Tells a selection bar which part of the chrome it fills.
class MornyePickSlot extends InheritedWidget {
  const MornyePickSlot({
    super.key,
    required this.place,
    required this.motion,
    this.binShown = kAlwaysCompleteAnimation,
    this.onBin,
    this.floating = false,
    this.blurEnabled = true,
    required super.child,
  });

  final MornyePickPlace place;
  final MornyePickMotion motion;

  /// How far the round bin has split off the bar.
  final Animation<double> binShown;

  /// Told whether the picked items can be deleted.
  final ValueChanged<bool>? onBin;

  /// Whether the bar keeps its glass inside 8 pt above and below.
  final bool floating;
  final bool blurEnabled;

  static MornyePickSlot? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<MornyePickSlot>();

  @override
  bool updateShouldNotify(MornyePickSlot oldWidget) =>
      place != oldWidget.place ||
      motion != oldWidget.motion ||
      binShown != oldWidget.binShown ||
      floating != oldWidget.floating ||
      blurEnabled != oldWidget.blurEnabled;
}

/// The actions of a selection bar as Mornye lays them out: up to four in
/// view, the round bin, and the others in groups for More.
typedef MornyePickActions = ({
  List<SelectionActionButton> inBar,
  SelectionActionButton? bin,
  List<List<SelectionActionButton>> more,
});

const _barOrder = [
  SelectionActionId.playNext,
  SelectionActionId.addToQueue,
  SelectionActionId.addToPlaylist,
  SelectionActionId.download,
  SelectionActionId.play,
];

const _tagTools = {
  SelectionActionId.editDetails,
  SelectionActionId.findLyrics,
  SelectionActionId.reEnrich,
};

const _audioTools = {
  SelectionActionId.convert,
  SelectionActionId.flacUpgrade,
  SelectionActionId.hiResCheck,
  SelectionActionId.replayGain,
  SelectionActionId.removeReplayGain,
};

const _sending = {
  SelectionActionId.transferToDevice,
  SelectionActionId.linkSend,
  SelectionActionId.linkSave,
  SelectionActionId.upload,
  SelectionActionId.saveOffline,
};

/// Splits [actions] into [slots] places, counting More as one of them.
MornyePickActions mornyePickActions(
  List<SelectionActionButton> actions, {
  int slots = 4,
}) {
  final bin = actions.where((action) => action.destructive).lastOrNull;
  final rest = [
    for (final action in actions)
      if (!identical(action, bin)) action,
  ];
  final ranked = [
    for (final id in _barOrder) ...rest.where((action) => action.id == id),
    ...rest.where((action) => !_barOrder.contains(action.id)),
  ];
  if (ranked.length <= slots) return (inBar: ranked, bin: bin, more: const []);
  final inBar = ranked.take(slots - 1).toList();
  final left = ranked.skip(slots - 1).toList();
  bool inGroup(SelectionActionButton action, Set<SelectionActionId> group) =>
      group.contains(action.id);
  return (
    inBar: inBar,
    bin: bin,
    more: [
      left
          .where(
            (action) => ![
              _tagTools,
              _audioTools,
              _sending,
            ].any((group) => inGroup(action, group)),
          )
          .toList(),
      for (final group in [_tagTools, _audioTools, _sending])
        left.where((action) => inGroup(action, group)).toList(),
    ]..removeWhere((group) => group.isEmpty),
  );
}

/// [entries] as actions, with what stands on providers read from [ref].
List<SelectionActionButton> selectionBarActions(
  List<Object> entries,
  BuildContext context,
  WidgetRef ref,
) => [
  for (final entry in entries)
    if (entry is SelectionActionSource)
      ...entry.selectionActions(context, ref)
    else
      entry as SelectionActionButton,
];

/// [label] without a "(n)" that repeats the [count] of picked items.
String plainSelectionLabel(String label, int count) {
  final suffix = ' ($count)';
  return label.endsWith(suffix)
      ? label.substring(0, label.length - suffix.length)
      : label;
}

/// [groups] as rows of the menu at [menu], which closes before an action.
List<List<MornyeMenuAction>> mornyePickMenuGroups(
  BuildContext menu,
  List<List<SelectionActionButton>> groups, {
  required int count,
}) => [
  for (final group in groups)
    [
      for (final action in group)
        MornyeMenuAction(
          icon: action.icon,
          label: plainSelectionLabel(action.label, count),
          destructive: action.destructive,
          onPressed: count == 0 || action.onPressed == null
              ? null
              : () {
                  Navigator.of(menu).pop();
                  action.onPressed!();
                },
        ),
    ],
];

/// Opens More's menu above or beside the control at [context].
Future<void> showMornyePickMenu(
  BuildContext context,
  List<List<SelectionActionButton>> groups, {
  required int count,
}) => showMornyeContextMenu<void>(
  context: context,
  preferAbove: true,
  builder: (menu) => MornyeContextMenu(
    dense: true,
    groups: mornyePickMenuGroups(menu, groups, count: count),
  ),
);

/// Runs the bin's [action]. The question it asks opens at the bin.
void runMornyeBin(BuildContext context, VoidCallback action) =>
    AnchoredQuestion.during(
      (question) => context.mounted
          ? showMornyeContextMenu<bool>(
              context: context,
              preferAbove: true,
              maxWidth: 300,
              builder: (menu) => MornyeMenuQuestion(
                title: question.title,
                content: question.content,
                confirmLabel: question.confirmLabel,
                onConfirm: () => Navigator.of(menu).pop(true),
              ),
            )
          : Future.value(false),
      action,
    );

/// A Mornye phone's or tablet's selection bar. The shell builds it twice,
/// for the page's toolbar and for the tab bar's place; without that chrome it
/// is one floating bar with both rows.
class MornyeSelectionBar extends ConsumerWidget {
  const MornyeSelectionBar({
    super.key,
    required this.selectedCount,
    required this.allSelected,
    required this.onClose,
    required this.onToggleSelectAll,
    required this.entries,
    this.emptyLabel,
  });

  final int selectedCount;
  final bool allSelected;
  final VoidCallback onClose;
  final VoidCallback onToggleSelectAll;

  /// Each a [SelectionActionButton] or a [SelectionActionSource].
  final List<Object> entries;

  /// The title while nothing is picked.
  final String? emptyLabel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final slot = MornyePickSlot.maybeOf(context);
    final top = _PickTitleRow(
      shown: slot?.motion.actions ?? kAlwaysCompleteAnimation,
      grown: slot?.motion.shape ?? kAlwaysCompleteAnimation,
      title: selectedCount == 0
          ? emptyLabel ?? context.l10n.downloadedAlbumTapToSelect
          : context.l10n.selectionSelected(selectedCount),
      allSelected: allSelected,
      onClose: onClose,
      onToggleSelectAll: onToggleSelectAll,
    );
    if (slot?.place == MornyePickPlace.top) return top;
    final actions = mornyePickActions(
      selectionBarActions(entries, context, ref),
    );
    final row = _PickActionRow(
      actions: actions,
      count: selectedCount,
      // A pill brings its own glass and is moved as a whole.
      slot: slot?.place == MornyePickPlace.pill ? null : slot,
    );
    if (slot != null) return row;
    final surface = Theme.of(context).colorScheme.surface;
    final standing = SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(20, 0, 20, 8),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox(height: 56, child: top),
              const SizedBox(height: 4),
              row,
            ],
          ),
        ),
      ),
    );
    // Its words stand over the page's own.
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0, 0.25],
          colors: [surface.withValues(alpha: 0), surface],
        ),
      ),
      child: standing,
    );
  }
}

/// Select All, how many are picked, and Done.
class _PickTitleRow extends ConsumerWidget {
  const _PickTitleRow({
    required this.shown,
    required this.grown,
    required this.title,
    required this.allSelected,
    required this.onClose,
    required this.onToggleSelectAll,
  });

  final Animation<double> shown;
  final Animation<double> grown;
  final String title;
  final bool allSelected;
  final VoidCallback onClose;
  final VoidCallback onToggleSelectAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    const label = TextStyle(fontSize: 17, fontWeight: FontWeight.w500);
    // Glass in a faded layer loses the page behind it, so it grows instead.
    Widget grow(Alignment from, Widget child) => Center(
      widthFactor: 1,
      child: ScaleTransition(
        scale: _Grown(grown),
        alignment: from,
        child: child,
      ),
    );
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return NavigationToolbar(
      middleSpacing: 8,
      leading: grow(
        rtl ? Alignment.centerRight : Alignment.centerLeft,
        MornyeGlassPress(
          radius: 22,
          child: MornyeGlass.navigation(
            radius: 22,
            tintColor: dark ? Colors.black : Colors.white,
            tintOpacity: dark ? 0.45 : 0.55,
            blurEnabled: ref.watch(mornyeBlurEnabledProvider),
            child: CupertinoButton(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              minimumSize: const Size(44, 44),
              onPressed: onToggleSelectAll,
              child: Text(
                allSelected ? l10n.actionDeselect : l10n.actionSelectAll,
                maxLines: 1,
                style: Theme.of(context).textTheme.bodyLarge
                    ?.merge(label)
                    .copyWith(color: scheme.onSurface),
              ),
            ),
          ),
        ),
      ),
      middle: FadeTransition(
        opacity: shown,
        child: Semantics(
          liveRegion: true,
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyLarge?.copyWith(
              fontSize: 17,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ),
      trailing: grow(
        rtl ? Alignment.centerLeft : Alignment.centerRight,
        Tooltip(
          message: l10n.dialogDone,
          child: SizedBox.square(
            dimension: 44,
            child: MornyeGlassPress(
              radius: 22,
              child: CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size.square(44),
                borderRadius: BorderRadius.circular(22),
                color: scheme.primary,
                onPressed: onClose,
                child: AppIcon.adaptive(
                  Icons.check,
                  size: 22,
                  color: scheme.onPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A scale that never goes below nothing while its spring settles.
class _Grown extends Animation<double> with AnimationWithParentMixin<double> {
  _Grown(this.parent);

  @override
  final Animation<double> parent;

  @override
  double get value => math.max(0, parent.value);
}

/// The actions in the tab bar's place, laid out as its tabs, and the bin.
class _PickActionRow extends StatelessWidget {
  const _PickActionRow({
    required this.actions,
    required this.count,
    required this.slot,
  });

  final MornyePickActions actions;
  final int count;
  final MornyePickSlot? slot;

  static const _height = 64.0;

  String _shortLabel(BuildContext context, SelectionActionButton action) =>
      action.id == SelectionActionId.addToPlaylist
      ? context.l10n.collectionPlaylist
      : plainSelectionLabel(action.label, count);

  @override
  Widget build(BuildContext context) {
    final slot = this.slot;
    final bin = actions.bin;
    final hasBin = bin != null;
    if (slot?.onBin case final tell?) {
      WidgetsBinding.instance.addPostFrameCallback((_) => tell(hasBin));
    }
    final picked = count > 0;
    final row = MediaQuery.withClampedTextScaling(
      maxScaleFactor: 1.35,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final action in actions.inBar)
            Expanded(
              child: _PickAction(
                icon: action.icon,
                label: _shortLabel(context, action),
                fullLabel: plainSelectionLabel(action.label, count),
                onPressed: picked ? action.onPressed : null,
              ),
            ),
          if (actions.more.isNotEmpty)
            Expanded(
              child: Builder(
                builder: (anchor) => _PickAction(
                  icon: Icons.more_horiz,
                  label: MaterialLocalizations.of(context).moreButtonTooltip,
                  onPressed: picked
                      ? () => showMornyePickMenu(
                          anchor,
                          actions.more,
                          count: count,
                        )
                      : null,
                ),
              ),
            ),
        ],
      ),
    );
    Widget glass(double radius, Widget child) => MornyeGlass.navigation(
      blurEnabled: slot?.blurEnabled ?? true,
      tintOpacity: MornyeTheme.navigationOpacity(context),
      refractionDepth: 0.45,
      radius: radius,
      child: child,
    );
    final binButton = bin == null
        ? null
        : AspectRatio(
            aspectRatio: 1,
            child: ScaleTransition(
              scale: _Grown(slot?.binShown ?? kAlwaysCompleteAnimation),
              child: MornyeMenuReturn(
                child: Builder(
                  builder: (anchor) => MornyeGlassPress(
                    radius: _height / 2,
                    child: glass(
                      _height / 2,
                      Tooltip(
                        message: bin.label,
                        child: CupertinoButton(
                          padding: EdgeInsets.zero,
                          minimumSize: Size.zero,
                          onPressed: picked && bin.onPressed != null
                              ? () => runMornyeBin(anchor, bin.onPressed!)
                              : null,
                          child: Center(
                            child: AppIcon.adaptive(
                              Icons.delete_outline,
                              size: 25,
                              color: _binColor(
                                context,
                                enabled: picked && bin.onPressed != null,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: row,
    );
    final line = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: slot == null
              ? glass(_height / 2, content)
              : FadeTransition(opacity: slot.motion.actions, child: content),
        ),
        if (binButton != null) ...[const SizedBox(width: 8), binButton],
      ],
    );
    if (slot == null) return SizedBox(height: _height, child: line);
    return Padding(
      padding: EdgeInsets.symmetric(vertical: slot.floating ? 8 : 0),
      child: line,
    );
  }

  static Color _binColor(BuildContext context, {required bool enabled}) {
    final red = Theme.of(context).brightness == Brightness.dark
        ? CupertinoColors.systemRed.darkColor
        : CupertinoColors.systemRed.color;
    return enabled ? red : red.withValues(alpha: 0.35);
  }
}

/// One action, as a tab is drawn.
class _PickAction extends StatelessWidget {
  const _PickAction({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.fullLabel,
  });

  final IconData icon;
  final String label;
  final String? fullLabel;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final color = onPressed == null
        ? onSurface.withValues(alpha: 0.3)
        : onSurface;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: fullLabel ?? label,
      onTap: onPressed,
      excludeSemantics: true,
      child: CupertinoButton(
        padding: EdgeInsets.zero,
        minimumSize: Size.zero,
        onPressed: onPressed == null
            ? null
            : () {
                HapticFeedback.selectionClick();
                onPressed!();
              },
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(mornyeIconFor(icon), size: 25, color: color),
            const SizedBox(height: 2),
            LayoutBuilder(
              builder: (context, constraints) => FittedBox(
                fit: BoxFit.scaleDown,
                child: ConstrainedBox(
                  // A longer word shrinks a little before it is cut.
                  constraints: BoxConstraints(
                    maxWidth: constraints.maxWidth * 1.25,
                  ),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The round bin's own way in and out of the tab bar's end.
class MornyeBinMotion {
  MornyeBinMotion(TickerProvider vsync)
    : _controller = AnimationController.unbounded(vsync: vsync, value: 0);

  final AnimationController _controller;
  bool _shown = false;

  Animation<double> get animation => _controller;

  void show(bool shown, {required bool still}) {
    if (shown == _shown) return;
    _shown = shown;
    final target = shown ? 1.0 : 0.0;
    if (still) {
      _controller.value = target;
      return;
    }
    _controller.animateWith(
      SpringSimulation(
        MornyeMotion.glassMorphSpring,
        _controller.value,
        target,
        _controller.velocity,
        snapToEnd: true,
      ),
    );
  }

  void dispose() => _controller.dispose();
}

/// A tablet's player, which sinks away for the actions on what is picked:
/// its tabs are at the top, so no bar there can turn into them.
class MornyePickPillSeat extends StatelessWidget {
  const MornyePickPillSeat({super.key, required this.child});

  final Widget child;

  static const _maxWidth = 600.0;

  /// How far below its place a part waits, in its own heights.
  static const _sunk = 2.4;

  @override
  Widget build(BuildContext context) {
    final pick = MornyePickState.maybeOf(context);
    if (pick == null) return child;
    final picking = pick.picking;
    Widget sinking(Animation<double> shown, Widget child) => SlideTransition(
      position: shown.drive(
        Tween(begin: const Offset(0, _sunk), end: Offset.zero),
      ),
      child: child,
    );
    return ConstrainedBox(
      constraints: BoxConstraints(
        // Without a song there is no player to give its room.
        minHeight: picking ? _PickActionRow._height : 0,
      ),
      child: Stack(
        alignment: Alignment.bottomCenter,
        clipBehavior: Clip.none,
        children: [
          IgnorePointer(
            ignoring: picking,
            child: ExcludeSemantics(
              excluding: picking,
              child: sinking(pick.motion.tabs, child),
            ),
          ),
          if (MornyePickBarContent.maybeOf(context)?.bar case final bar?)
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: IgnorePointer(
                ignoring: !picking,
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: _maxWidth),
                    child: sinking(
                      pick.motion.actions,
                      MornyePickSlot(
                        place: MornyePickPlace.pill,
                        motion: pick.motion,
                        child: bar,
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// The top row over the page's toolbar, where its own buttons gave way.
class MornyePickTitleBar extends StatelessWidget {
  const MornyePickTitleBar({
    super.key,
    required this.motion,
    required this.picking,
    required this.covers,
    required this.child,
  });

  final MornyePickMotion motion;
  final bool picking;

  /// Whether the page keeps something in the toolbar's place, such as a
  /// search field, which this row then covers.
  final bool covers;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final surface = Theme.of(context).colorScheme.surface;
    final side = context.tokens.gapLg;
    final insets = MediaQuery.viewPaddingOf(context);
    return IgnorePointer(
      ignoring: !picking,
      child: ExcludeSemantics(
        excluding: !picking,
        child: Stack(
          children: [
            if (covers)
              Positioned.fill(
                child: FadeTransition(
                  opacity: motion.actions,
                  child: Listener(
                    behavior: HitTestBehavior.opaque,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          stops: const [0, 0.82, 1],
                          colors: [
                            surface,
                            surface,
                            surface.withValues(alpha: 0),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                side + insets.left,
                insets.top,
                side + insets.right,
                covers ? 16 : 0,
              ),
              child: SizedBox(
                height: kToolbarHeight,
                child: MornyePickSlot(
                  place: MornyePickPlace.top,
                  motion: motion,
                  child: child,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
