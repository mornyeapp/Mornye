import 'package:cupertino_ui/cupertino_ui.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_icons.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_content_card.dart';
import 'package:mornye/widgets/app_switch.dart';
import 'package:mornye/widgets/desktop/desktop_info_section.dart';
import 'package:mornye/widgets/settings_form.dart'
    show SettingsFormPushButton, settingsFormButtonFace;
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/metadata_text_field.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/transition_tap_guard.dart';

/// Grouped option list used by the metadata editor pickers.
class MetadataEditorOptions extends StatelessWidget {
  final List<Widget> children;

  const MetadataEditorOptions({super.key, required this.children});

  @override
  Widget build(BuildContext context) {
    if (!context.isMornye) {
      // Every option is one row of the connected group.
      return SettingsGroup(connected: children.isNotEmpty, children: children);
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Material(
        color: MornyeTheme.controlFill(context),
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: Column(mainAxisSize: MainAxisSize.min, children: children),
      ),
    );
  }
}

class MetadataEditorQuickSelectButton extends StatelessWidget {
  final String label;
  final VoidCallback onTap;
  final ColorScheme cs;
  final bool fetching;

  const MetadataEditorQuickSelectButton({
    super.key,
    required this.label,
    required this.onTap,
    required this.cs,
    required this.fetching,
  });

  @override
  Widget build(BuildContext context) {
    if (desktopInfoLayout(context)) {
      return SettingsFormPushButton(
        title: label,
        onPressed: fetching ? null : onTap,
      );
    }
    if (context.isMornye) {
      return CupertinoButton(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        onPressed: fetching ? null : onTap,
        child: Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: cs.primary),
        ),
      );
    }
    // The shared outlined button keeps the 48dp touch target.
    return ExpressiveButton(
      outlined: true,
      onPressed: fetching ? null : onTap,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12),
      ),
      child: Text(label),
    );
  }
}

class MetadataEditorSwitchField extends StatelessWidget {
  final ColorScheme colorScheme;
  final String label;
  final String subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  const MetadataEditorSwitchField({
    super.key,
    required this.colorScheme,
    required this.label,
    required this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final cs = colorScheme;
    if (desktopInfoLayout(context)) {
      // A checkbox in the field column, its title and note beside it.
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const SizedBox(
              width: metadataEditorLabelWidth + desktopInfoLabelGap - 4,
            ),
            SizedBox.square(
              dimension: 24,
              child: CupertinoCheckbox(
                value: value,
                activeColor: cs.primary,
                onChanged: (checked) => onChanged(checked ?? false),
              ),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(!value),
                child: Padding(
                  padding: const EdgeInsets.only(top: 3),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(label, style: desktopInfoValueStyle(context)),
                      Text(
                        subtitle,
                        style: desktopInfoNoteStyle(
                          context,
                        ).copyWith(fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    final last = context.isMornye && MetadataLastField.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: last ? 0 : 14),
      child: Column(
        children: [
          Material(
            color: metadataEditorFieldFill(context, cs),
            borderRadius: BorderRadius.circular(metadataEditorBoxRadius),
            clipBehavior: Clip.antiAlias,
            child: AppSwitchListTile(
              adaptive: true,
              value: value,
              onChanged: onChanged,
              contentPadding: EdgeInsets.symmetric(
                horizontal: context.isMornye ? 0 : 16,
              ),
              title: Text(label, style: Theme.of(context).textTheme.bodyLarge),
              subtitle: Text(
                subtitle,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
          ),
          if (context.isMornye && !last) const Divider(height: 0.5),
        ],
      ),
    );
  }
}

class MetadataEditorSelectionField extends StatelessWidget {
  final ColorScheme colorScheme;
  final String label;
  final String value;
  final VoidCallback onTap;
  final bool enabled;

  const MetadataEditorSelectionField({
    super.key,
    required this.colorScheme,
    required this.label,
    required this.value,
    required this.onTap,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final cs = colorScheme;
    if (desktopInfoLayout(context)) {
      // A label beside a pop-up button showing the choice.
      return Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Row(
          children: [
            SizedBox(
              width: metadataEditorLabelWidth,
              child: Text(
                label,
                textAlign: TextAlign.end,
                style: desktopInfoNoteStyle(context),
              ),
            ),
            const SizedBox(width: desktopInfoLabelGap),
            Flexible(
              child: MouseRegion(
                cursor: enabled ? SystemMouseCursors.click : MouseCursor.defer,
                child: GestureDetector(
                  onTap: enabled ? onTap : null,
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 22),
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    decoration: settingsFormButtonFace(
                      context,
                      enabled: enabled,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            value,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: desktopInfoValueStyle(context).copyWith(
                              color: enabled
                                  ? cs.onSurface
                                  : cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(
                          CupertinoIcons.chevron_up_chevron_down,
                          size: 11,
                          color: cs.onSurfaceVariant,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }
    if (context.isMornye) {
      final last = MetadataLastField.of(context);
      return Padding(
        padding: EdgeInsets.only(bottom: last ? 0 : 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            CupertinoButton(
              color: metadataEditorFieldFill(context, cs),
              disabledColor: Colors.transparent,
              borderRadius: BorderRadius.circular(16),
              padding: const EdgeInsets.only(top: 6, bottom: 12),
              minimumSize: Size.zero,
              onPressed: enabled ? onTap : null,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      value,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                        color: enabled ? cs.onSurface : cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Icon(
                    CupertinoIcons.chevron_up_chevron_down,
                    size: 16,
                    color: cs.primary,
                  ),
                ],
              ),
            ),
            if (!last) const Divider(height: 0.5),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            // A phone lines the label up with the text in the box.
            padding: EdgeInsetsDirectional.only(
              start: materialPhoneLayout(context) ? 16 : 4,
              bottom: 6,
            ),
            child: Text(
              label,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: enabled ? cs.onSurfaceVariant : cs.outline,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.1,
              ),
            ),
          ),
          _OpenerBox(
            colorScheme: cs,
            text: value,
            onTap: enabled ? onTap : null,
          ),
        ],
      ),
    );
  }
}

/// The box of a row that opens something: a choice, or a section set as
/// [MetadataEditorSectionCard.boxed].
class _OpenerBox extends StatelessWidget {
  const _OpenerBox({
    required this.colorScheme,
    required this.text,
    required this.onTap,
    this.open = false,
  });

  final ColorScheme colorScheme;
  final String text;
  final VoidCallback? onTap;
  final bool open;

  @override
  Widget build(BuildContext context) {
    final cs = colorScheme;
    final enabled = onTap != null;
    final turn = AppMotion.spatialFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return Material(
      color: metadataEditorFieldFill(context, cs),
      borderRadius: BorderRadius.circular(metadataEditorBoxRadius),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 12, 14),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  text,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                    color: enabled ? cs.onSurface : cs.outline,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              AnimatedRotation(
                turns: open ? 0.5 : 0,
                duration: turn.duration,
                curve: turn.curve,
                child: Icon(
                  context.adaptiveIcon(Icons.expand_more_rounded),
                  color: enabled ? cs.onSurfaceVariant : cs.outline,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Titled section card. When [onHeaderTap] is set the header is a full-width
/// tappable row (ripple clipped to the card) with an auto chevron.
class MetadataEditorSectionCard extends StatelessWidget {
  final ColorScheme colorScheme;
  final IconData icon;
  final String title;
  final List<Widget> children;
  final VoidCallback? onHeaderTap;
  final bool expanded;

  /// On a phone, a folding section opens from a choice's box instead of a
  /// bare label.
  final bool boxed;

  const MetadataEditorSectionCard({
    super.key,
    required this.colorScheme,
    required this.icon,
    required this.title,
    required this.children,
    this.onHeaderTap,
    this.expanded = true,
    this.boxed = false,
  });

  RoundedRectangleBorder _sectionCardShape(ColorScheme cs) {
    return RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: BorderSide(color: cs.outlineVariant.withValues(alpha: 0.5)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = colorScheme;
    final collapsible = onHeaderTap != null;
    const inset = 16.0;
    // The chevron turns on the fast spatial spring. The card's height moves
    // the sections below it, so it unfolds on springs that stop at its size
    // (an expressive overshoot would be several fields tall); reduced motion
    // changes both at once.
    const still = AppMotionSpec(Duration.zero, Curves.linear);
    final turn = AppMotion.spatialFast(
      context,
      still,
      mornye: MornyeMotion.fast,
    );
    final unfold = AppMotion.surface(context);

    if (desktopInfoLayout(context)) {
      // A plain group: hairline, 15pt title (a disclosure when it folds)
      // and the fields, with no card or icon.
      return Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: DesktopInfoSection(
          title: title,
          trailing: collapsible
              ? DesktopGlyphButton(
                  icon: expanded
                      ? CupertinoIcons.chevron_up
                      : CupertinoIcons.chevron_down,
                  label: title,
                  size: 22,
                  glyphSize: 13,
                  onPressed: onHeaderTap,
                )
              : null,
          onHeaderTap: onHeaderTap,
          children: children,
        ),
      );
    }

    if (materialPhoneLayout(context)) {
      return _buildPhone(context, turn: turn, unfold: unfold);
    }

    final headerRow = Row(
      children: [
        Icon(context.adaptiveIcon(icon), size: 20, color: cs.primary),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
              color: cs.onSurface,
            ),
          ),
        ),
        if (collapsible)
          AnimatedRotation(
            turns: expanded ? 0.5 : 0,
            duration: turn.duration,
            curve: turn.curve,
            child: Icon(
              context.isMornye
                  ? CupertinoIcons.chevron_down
                  : Icons.expand_more,
              size: 22,
              color: cs.onSurfaceVariant,
            ),
          ),
      ],
    );

    final Widget header = collapsible
        ? Semantics(
            button: true,
            expanded: expanded,
            child: InkWell(
              onTap: onHeaderTap,
              child: Padding(
                padding: EdgeInsets.fromLTRB(inset, 16, inset, 16),
                child: headerRow,
              ),
            ),
          )
        : Padding(
            padding: EdgeInsets.fromLTRB(inset, 16, inset, 8),
            child: headerRow,
          );

    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        _fields(
          unfold,
          children.isEmpty
              ? null
              : Padding(
                  padding: EdgeInsets.fromLTRB(inset, 0, inset, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: context.isMornye
                        ? [
                            for (final (index, child) in children.indexed)
                              MetadataLastField(
                                last: index == children.length - 1,
                                child: child,
                              ),
                          ]
                        : children,
                  ),
                ),
        ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: context.isMornye
          ? Material(
              color: MornyeTheme.controlFill(context),
              borderRadius: BorderRadius.circular(28),
              clipBehavior: Clip.antiAlias,
              child: DividerTheme(
                data: DividerTheme.of(
                  context,
                ).copyWith(color: MornyeTheme.metadataDividerColor(context)),
                child: column,
              ),
            )
          : AppContentCard(
              elevation: 0,
              margin: EdgeInsets.zero,
              color: settingsGroupColor(context),
              shape: _sectionCardShape(cs),
              clipBehavior: Clip.antiAlias,
              child: column,
            ),
    );
  }

  /// A phone's section: a quiet label over fields that are boxes of their
  /// own, with no card around them. A folding section's label is the row.
  Widget _buildPhone(
    BuildContext context, {
    required AppMotionSpec turn,
    required AppMotionSpec unfold,
  }) {
    final cs = colorScheme;
    final tokens = context.tokens;
    // Lined up with the text inside the fields below.
    const inset = 16.0;
    final label = Text(
      title,
      style: Theme.of(context).textTheme.titleSmall?.copyWith(
        color: cs.onSurfaceVariant,
        fontWeight: FontWeight.w700,
      ),
    );
    final collapsible = onHeaderTap != null;
    final Widget header = collapsible && boxed
        ? Semantics(
            button: true,
            expanded: expanded,
            child: _OpenerBox(
              colorScheme: cs,
              text: title,
              onTap: onHeaderTap,
              open: expanded,
            ),
          )
        : collapsible
        ? Semantics(
            button: true,
            expanded: expanded,
            child: InkWell(
              onTap: onHeaderTap,
              borderRadius: BorderRadius.circular(tokens.radiusControl),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: tokens.minTouchTarget),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(inset, 0, 8, 0),
                  child: Row(
                    children: [
                      Expanded(child: label),
                      AnimatedRotation(
                        turns: expanded ? 0.5 : 0,
                        duration: turn.duration,
                        curve: turn.curve,
                        child: Icon(
                          context.adaptiveIcon(Icons.expand_more),
                          size: 22,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          )
        : Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(inset, 0, inset, 12),
            child: Semantics(header: true, child: label),
          );
    final column = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        header,
        _fields(
          unfold,
          children.isEmpty
              ? null
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (collapsible && boxed) SizedBox(height: tokens.gapMd),
                    ...children,
                  ],
                ),
        ),
      ],
    );
    return Padding(
      // The fields keep 14 below each; a section starts 32 under the last.
      padding: EdgeInsets.only(top: collapsible && !boxed ? 4 : 18),
      child: column,
    );
  }

  Widget _fields(AppMotionSpec motion, Widget? child) {
    // Keep animating changes inside an open section, such as the arrival
    // of the search results. The fold itself only moves the clipping edge.
    final fields = child == null || motion.duration == Duration.zero
        ? child
        : AnimatedSize(
            duration: motion.duration,
            curve: motion.curve,
            alignment: Alignment.topCenter,
            child: child,
          );
    if (onHeaderTap == null) return fields ?? const SizedBox.shrink();
    return _FieldFold(motion: motion, child: fields);
  }
}

/// A closing section keeps its fields under the moving edge. Tapping the
/// header again uncovers the very same fields, including the text selection.
class _FieldFold extends StatefulWidget {
  const _FieldFold({required this.motion, required this.child});

  final AppMotionSpec motion;
  final Widget? child;

  @override
  State<_FieldFold> createState() => _FieldFoldState();
}

class _FieldFoldState extends State<_FieldFold>
    with SingleTickerProviderStateMixin {
  late final AnimationController _height;
  Widget? _leaving;

  @override
  void initState() {
    super.initState();
    _height = AnimationController(
      vsync: this,
      value: widget.child == null ? 0 : 1,
    )..addStatusListener(_settled);
  }

  void _settled(AnimationStatus status) {
    if (status.isDismissed && _leaving != null) {
      setState(() => _leaving = null);
    }
  }

  @override
  void didUpdateWidget(_FieldFold oldWidget) {
    super.didUpdateWidget(oldWidget);
    final motion = widget.motion;
    final open = widget.child != null;
    if (motion.duration == Duration.zero) {
      _leaving = null;
      _height.value = open ? 1 : 0;
    } else if (open && oldWidget.child == null) {
      _leaving = null;
      _height.animateTo(1, duration: motion.duration, curve: motion.curve);
    } else if (!open && oldWidget.child != null) {
      _leaving = oldWidget.child;
      _height.animateBack(0, duration: motion.duration, curve: motion.curve);
    }
  }

  @override
  void dispose() {
    _height.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final fields = widget.child ?? _leaving;
    if (fields == null) return const SizedBox.shrink();
    final closing = widget.child == null;
    return SizeTransition(
      sizeFactor: _height,
      alignment: Alignment.topCenter,
      child: ExcludeSemantics(
        excluding: closing,
        child: ExcludeFocus(
          excluding: closing,
          child: TransitionTapGuard(
            ignoring: closing,
            child: RepaintBoundary(child: fields),
          ),
        ),
      ),
    );
  }
}
