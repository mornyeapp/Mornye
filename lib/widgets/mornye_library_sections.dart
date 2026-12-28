import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/open_audio_controller.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/album_detail_header.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/header_toolbar_actions.dart';
import 'package:mornye/widgets/mornye_glass_press.dart';
import 'package:mornye/widgets/open_audio_button.dart';
import 'package:mornye/widgets/profile_avatar.dart';
import 'package:mornye/widgets/reorder_lift.dart' show DragHandleArea;

const _still = AppMotionSpec(Duration.zero, Curves.linear);

/// The Library title's trailing controls: Search and Edit in one glass
/// capsule beside the profile avatar, and one accent Done button while the
/// rows are edited. [swap] runs from 0 at rest to 1 while editing.
class MornyeLibraryHeaderControls extends StatelessWidget {
  const MornyeLibraryHeaderControls({
    super.key,
    required this.swap,
    required this.editing,
    required this.onSearch,
    required this.onEdit,
    required this.onDone,
  });

  /// The capsule of two 44 pt symbols, a 6 pt gap and the 56 pt avatar.
  static const double width = 154;

  final Animation<double> swap;
  final bool editing;
  final VoidCallback onSearch;

  /// Null where the page has no rows to edit, which leaves the place to
  /// opening files.
  final VoidCallback? onEdit;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    final rest = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        HeaderToolbarGroup(
          children: [
            HeaderCircleButton(
              icon: Icons.search,
              tooltip: l10n.librarySearchHint,
              onPressed: onSearch,
            ),
            if (onEdit != null)
              HeaderCircleButton(
                icon: Icons.checklist,
                tooltip: l10n.libraryEditSections,
                onPressed: onEdit,
              )
            else
              Consumer(
                builder: (context, ref, _) => HeaderCircleButton(
                  icon: CupertinoIcons.waveform,
                  tooltip: l10n.openAudio,
                  onPressed: ref.watch(openAudioControllerProvider)
                      ? null
                      : () => showOpenAudioMenu(context, ref),
                ),
              ),
          ],
        ),
        const SizedBox(width: 6),
        const HomeProfileButton(),
      ],
    );
    // In the avatar's place, as large as the avatar.
    final done = Tooltip(
      message: l10n.dialogDone,
      child: SizedBox.square(
        dimension: 56,
        child: Center(
          child: SizedBox.square(
            dimension: 44,
            child: MornyeGlassPress(
              radius: 22,
              child: CupertinoButton(
                padding: EdgeInsets.zero,
                minimumSize: const Size.square(44),
                borderRadius: BorderRadius.circular(22),
                color: colors.primary,
                onPressed: onDone,
                child: AppIcon.adaptive(
                  Icons.check,
                  size: 22,
                  color: colors.onPrimary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return AnimatedBuilder(
      animation: swap,
      builder: (context, _) {
        // The glass morph spring passes its target a little: scale follows
        // it, opacity stops at the ends.
        final t = swap.value;
        final shown = t.clamp(0.0, 1.0);
        final end = AlignmentDirectional.centerEnd.resolve(
          Directionality.of(context),
        );
        return Stack(
          alignment: AlignmentDirectional.centerEnd,
          children: [
            if (shown < 1)
              KeyedSubtree(
                key: const ValueKey('rest'),
                child: IgnorePointer(
                  ignoring: editing,
                  child: ExcludeSemantics(
                    excluding: editing,
                    child: Opacity(
                      opacity: 1 - shown,
                      child: Transform.scale(
                        scale: 1 - 0.15 * t,
                        alignment: end,
                        child: rest,
                      ),
                    ),
                  ),
                ),
              ),
            if (shown > 0)
              KeyedSubtree(
                key: const ValueKey('done'),
                child: IgnorePointer(
                  ignoring: !editing,
                  child: ExcludeSemantics(
                    excluding: !editing,
                    child: Opacity(
                      opacity: shown,
                      child: Transform.scale(
                        scale: 0.6 + 0.4 * t,
                        // Still a picture while the spring passes its end.
                        filterQuality: t != 1 ? FilterQuality.low : null,
                        child: done,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// One row of the Mornye Library overview. While [edit] runs toward 1 a
/// selection circle slides in before the icon and the chevron gives way to
/// a drag handle.
class MornyeLibrarySectionRow extends StatelessWidget {
  const MornyeLibrarySectionRow({
    super.key,
    required this.index,
    required this.icon,
    required this.label,
    required this.edit,
    required this.editing,
    required this.onOpen,
    this.checked = true,
    this.onToggle,
    this.badge = 0,
    this.editable = true,
    this.onMoveUp,
    this.onMoveDown,
  });

  /// Space before the icon, inside the row, so a dragged row has a margin.
  static const double padding = 12;

  /// The glyph's square, its gap to the label and the row's height, as
  /// measured on the reference app's phone Library.
  static const double _iconSize = 26;
  static const double _titleGap = 13;
  static const double _rowHeight = 51;
  static const double _labelSize = 17;
  static const double _circle = 24;
  static const double _circleGap = 16;

  final int index;
  final IconData icon;
  final String label;
  final Animation<double> edit;

  /// Whether the rows are being edited; [edit] may still be on its way.
  final bool editing;
  final VoidCallback? onOpen;

  /// Whether the section shows outside editing.
  final bool checked;
  final VoidCallback? onToggle;

  /// A count shown before the chevron when above zero.
  final int badge;

  /// A row that is not a section, such as an action, leaves while editing.
  final bool editable;
  final VoidCallback? onMoveUp;
  final VoidCallback? onMoveDown;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final colors = Theme.of(context).colorScheme;
    return AnimatedBuilder(
      animation: edit,
      builder: (context, _) {
        final t = edit.value.clamp(0.0, 1.0);
        // An unchecked section is listed only while editing.
        final presence = editable ? (checked ? 1.0 : t) : 1 - t;
        final slot = editable ? t : 0.0;
        final tile = ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: padding),
          minTileHeight: _rowHeight,
          minVerticalPadding: 8,
          minLeadingWidth: _iconSize,
          horizontalTitleGap: _titleGap,
          leading: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Sits past the leading edge and slides in as the slot opens.
              Align(
                alignment: AlignmentDirectional.centerEnd,
                widthFactor: slot,
                child: Opacity(
                  opacity: slot,
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: _circleGap),
                    child: _SelectionCircle(checked: checked),
                  ),
                ),
              ),
              AppIcon.adaptive(icon, color: colors.onSurface, size: _iconSize),
            ],
          ),
          title: Text(label, style: const TextStyle(fontSize: _labelSize)),
          trailing: editable
              ? SizedBox(
                  height: 44,
                  child: Stack(
                    alignment: AlignmentDirectional.centerEnd,
                    children: [
                      Opacity(
                        opacity: 1 - slot,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (badge > 0) ...[
                              Badge(label: Text('$badge')),
                              const SizedBox(width: 8),
                            ],
                            AppIcon.adaptive(
                              Icons.chevron_right,
                              size: 18,
                              color: colors.onSurfaceVariant.withValues(
                                alpha: 0.6,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Opacity(
                        opacity: slot,
                        child: ExcludeSemantics(
                          child: DragHandleArea(
                            index: index,
                            enabled: editing,
                            child: SizedBox.square(
                              dimension: 44,
                              child: Align(
                                alignment: AlignmentDirectional.centerEnd,
                                child: AppIcon.adaptive(
                                  Icons.drag_handle,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              : null,
          onTap: editing ? onToggle : onOpen,
        );
        final row = Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // The desktop shell paints its background without a Material,
            // which would hide the row's ink.
            Material(
              type: MaterialType.transparency,
              child: ReorderableDelayedDragStartListener(
                index: index,
                enabled: editing && editable,
                child: Semantics(
                  checked: editing && editable ? checked : null,
                  customSemanticsActions: editing && editable
                      ? {
                          CustomSemanticsAction(label: l10n.queueMoveUp):
                              ?onMoveUp,
                          CustomSemanticsAction(label: l10n.queueMoveDown):
                              ?onMoveDown,
                        }
                      : null,
                  child: tile,
                ),
              ),
            ),
            // Starts under the label, wherever the label sits.
            Divider(
              height: 1,
              indent:
                  padding +
                  _iconSize +
                  _titleGap +
                  (_circle + _circleGap) * slot,
              endIndent: padding,
            ),
          ],
        );
        return ClipRect(
          child: Align(
            alignment: AlignmentDirectional.topStart,
            heightFactor: presence,
            child: Opacity(opacity: presence, child: row),
          ),
        );
      },
    );
  }
}

/// A filled accent circle with a check, or an empty ring.
class _SelectionCircle extends StatelessWidget {
  const _SelectionCircle({required this.checked});

  final bool checked;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final motion = AppMotion.spatialFast(
      context,
      _still,
      mornye: MornyeMotion.fast,
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(end: checked ? 1 : 0),
      duration: motion.duration,
      curve: motion.curve,
      builder: (context, value, _) {
        final fill = value.clamp(0.0, 1.0);
        return Container(
          width: MornyeLibrarySectionRow._circle,
          height: MornyeLibrarySectionRow._circle,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: colors.primary.withValues(alpha: fill),
            border: Border.all(
              color: Color.lerp(colors.outline, colors.primary, fill)!,
              width: 1.5,
            ),
          ),
          child: fill == 0
              ? null
              : Opacity(
                  opacity: fill,
                  child: Transform.scale(
                    scale: 0.5 + 0.5 * value,
                    filterQuality: fill < 1 ? FilterQuality.low : null,
                    child: AppIcon.adaptive(
                      Icons.check,
                      size: 15,
                      color: colors.onPrimary,
                    ),
                  ),
                ),
        );
      },
    );
  }
}

/// What a tablet's sidebar takes over from the page: it folds away as the
/// sidebar comes, and what follows moves up into its place.
class MornyeSidebarFold extends StatelessWidget {
  const MornyeSidebarFold({
    super.key,
    required this.folded,
    required this.child,
  });

  final bool folded;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = AppMotion.spatial(
      context,
      _still,
      mornye: MornyeMotion.standard,
    );
    return TweenAnimationBuilder<double>(
      tween: Tween(end: folded ? 0 : 1),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : motion.duration,
      curve: motion.curve,
      child: child,
      builder: (context, value, child) {
        final shown = value.clamp(0.0, 1.0);
        if (shown == 0) return const SizedBox.shrink();
        return IgnorePointer(
          ignoring: folded,
          child: ClipRect(
            clipBehavior: shown < 1 ? Clip.hardEdge : Clip.none,
            child: Align(
              alignment: AlignmentDirectional.bottomStart,
              heightFactor: shown,
              child: Opacity(opacity: shown, child: child),
            ),
          ),
        );
      },
    );
  }
}
