import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/look_layout.dart';
import 'package:mornye/utils/look_text.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/player_look/look_ground.dart';
import 'package:mornye/widgets/player_look/look_playback.dart';
import 'package:mornye/widgets/player_look/look_player.dart';
import 'package:mornye/widgets/player_look/look_timeline.dart';
import 'package:mornye/widgets/player_look/look_title.dart';

/// The docked player of [LookLayout.panel]: along the bottom of a phone, as
/// tall as its parts, or down the side of a larger window.
class LookPanel extends StatefulWidget {
  const LookPanel({
    super.key,
    required this.look,
    required this.form,
    required this.cover,
    this.bottom = 0,
    this.inside,
    this.onMore,
    this.onClose,
    this.touches = true,
    this.overlay,
  });

  final PlayerLook look;
  final LookForm form;
  final ColorScheme cover;

  /// The lower inset of a phone.
  final double bottom;

  /// The words or the queue, between the title and the timeline of a
  /// standing panel, whose cover then gives its room away.
  final Widget? inside;

  /// Called with the context of its button.
  final ValueChanged<BuildContext>? onMore;

  /// Closes a standing panel; a phone's is dragged away.
  final VoidCallback? onClose;
  final bool touches;
  final Widget Function(BuildContext context, LookFrame frame)? overlay;

  /// The width of a standing panel, and the space around it.
  static const width = 400.0;
  static const room = 12.0;

  @override
  State<LookPanel> createState() => _LookPanelState();
}

class _LookPanelState extends State<LookPanel> {
  Size? _size;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => _panel(context, constraints),
  );

  Widget _panel(BuildContext context, BoxConstraints constraints) {
    final look = widget.look;
    final phone = widget.form == LookForm.phone;
    final scheme = Theme.of(context).colorScheme;
    final playback = LookPlayback.of(context);
    final scale = phone ? constraints.maxWidth / LookForm.phone.width : 1.0;
    final page = look.page(widget.form);
    final width = constraints.maxWidth / scale;
    final letters = LookTextScaler.of(context).letters;
    final outer = MediaQuery.of(context);
    final (:layout, :height) = layOutPanel(
      look,
      widget.form,
      width: width,
      room: phone ? null : constraints.maxHeight,
      small: widget.inside != null,
      letters: letters,
      lyrics: false,
      upcoming: widget.touches
          ? playback.next.length
          : math.max(1, playback.next.length),
      titleHeight: (width, size, lines) => lookTitleHeight(
        context,
        playback.title,
        look.title,
        width,
        size,
        lines,
      ),
    );
    final size = Size(width, height);
    final jumps = _size != null && _size != size;
    _size = size;
    final art = lookArtShown(look, lyrics: false);
    final items = {
      for (final MapEntry(:key, :value) in layout.items.entries)
        key: value.h != 0 ? value : value.copyWith(h: value.w * art.tall),
    };
    final corners = phone
        ? const BorderRadius.vertical(top: Radius.circular(28))
        : BorderRadius.circular(28);
    final line = items[LookSlot.line] ?? items[LookSlot.buttons]!;
    final fade = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 200), Curves.easeOut),
    );

    return SizedBox(
      width: constraints.maxWidth,
      height: height * scale + widget.bottom,
      child: Material(
        color: scheme.surfaceContainerLow,
        borderRadius: corners,
        clipBehavior: Clip.antiAlias,
        child: LookTextScale(
          child: Stack(
            children: [
              Positioned.fill(
                child: LookGround(
                  background: look.background,
                  texts: look.background == null
                      ? const []
                      : [
                          for (final slot in const [
                            LookSlot.title,
                            LookSlot.line,
                            LookSlot.volume,
                          ])
                            if (switch (items[slot]) {
                                  final item? when slot == LookSlot.line =>
                                    LookTimeline.withTimes(item, letters),
                                  final item => item,
                                }
                                case final item?)
                              Rect.fromLTWH(
                                item.left * scale,
                                item.top * scale,
                                item.w * scale,
                                item.h * scale,
                              ),
                        ],
                ),
              ),
              Positioned(
                left: 0,
                top: 0,
                width: constraints.maxWidth,
                height: height * scale,
                child: FittedBox(
                  fit: BoxFit.fill,
                  child: SizedBox.fromSize(
                    size: size,
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        if (phone)
                          Positioned(
                            left: width / 2 - 16,
                            top: 11,
                            width: 32,
                            height: 4,
                            child: DecoratedBox(
                              decoration: ShapeDecoration(
                                color: scheme.onSurfaceVariant,
                                shape: const StadiumBorder(),
                              ),
                            ),
                          ),
                        for (final slot in layout.order)
                          LookPlaced(
                            key: ValueKey(slot),
                            item: items[slot],
                            shift: Offset.zero,
                            jumps: jumps,
                            builder: (context, item) => LookPartView(
                              slot: slot,
                              item: item,
                              look: look,
                              parts: phone
                                  ? ({...page.parts}..remove(LookPart.upNext))
                                  : page.parts,
                              art: art,
                              cover: widget.cover,
                              touches: widget.touches,
                              titleLines: layout.titleLines,
                            ),
                          ),
                        if (!phone)
                          Positioned(
                            left: 12,
                            right: 12,
                            top: standingPanelInside,
                            height: math.max(
                              0,
                              line.top - standingPanelInside - 12,
                            ),
                            child: AnimatedSwitcher(
                              duration: fade.duration,
                              // A list has room for every text size.
                              child: MediaQuery(
                                key: widget.inside?.key,
                                data: outer,
                                child: widget.inside ?? const SizedBox(),
                              ),
                            ),
                          ),
                        if (widget.onClose case final close?)
                          Positioned(
                            left: 6,
                            top: 8,
                            child: IconButton(
                              key: const ValueKey('look-panel-close'),
                              tooltip: MaterialLocalizations.of(
                                context,
                              ).closeButtonTooltip,
                              onPressed: close,
                              color: scheme.onSurfaceVariant,
                              icon: const AppIcon(Icons.close),
                            ),
                          ),
                        if (widget.onMore case final more?)
                          Positioned(
                            right: phone ? 8 : 6,
                            top: phone ? 54 : 8,
                            child: Builder(
                              builder: (button) => IconButton(
                                tooltip: MaterialLocalizations.of(
                                  context,
                                ).moreButtonTooltip,
                                onPressed: () => more(button),
                                color: scheme.onSurfaceVariant,
                                icon: const AppIcon(Icons.more_vert),
                              ),
                            ),
                          ),
                        if (widget.overlay case final overlay?)
                          Positioned.fill(
                            child: overlay(
                              context,
                              LookFrame(
                                stage: LookStage.fit(widget.form, size),
                                items: items,
                                order: layout.order,
                                shift: Offset.zero,
                                letters: letters,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
