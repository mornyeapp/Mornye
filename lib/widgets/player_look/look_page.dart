import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/providers/player_look_provider.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/utils/look_layout.dart';
import 'package:mornye/widgets/player_look/look_player.dart';
import 'package:mornye/widgets/player_look/look_queue.dart';

/// Whether the window has room for a player people put together. A phone on
/// its side and a short window keep the app's own.
bool lookFits(BuildContext context) {
  if (context.isMornye) return false;
  final size = MediaQuery.sizeOf(context);
  return size.width < size.height
      ? !materialPlayerShort(context)
      : size.height >= 520 && size.width >= 720;
}

/// The player that takes the place of the app's own in this window.
PlayerLook? watchShownLook(BuildContext context, WidgetRef ref) {
  final look = ref.watch(shownPlayerLookProvider);
  return look != null && lookFits(context) ? look : null;
}

/// The player that docks beside the pages of this window.
PlayerLook? watchDockedLook(BuildContext context, WidgetRef ref) {
  final look = ref.watch(dockedPlayerLookProvider);
  return look != null && lookFits(context) ? look : null;
}

/// A whole page of a player, live.
class OwnPlayerPage extends StatelessWidget {
  const OwnPlayerPage({
    super.key,
    required this.look,
    required this.cover,
    required this.computer,
    required this.header,
    this.insets = EdgeInsets.zero,
  });

  final PlayerLook look;

  /// The scheme of the song's cover ([LookThemed]).
  final ColorScheme cover;
  final bool computer;
  final LookHeader header;
  final EdgeInsets insets;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final form = lookFormFor(constraints.biggest, computer: computer);
      return look.layout == LookLayout.queue
          ? LookQueue(
              look: look,
              form: form,
              cover: cover,
              header: header,
              insets: insets,
            )
          : LookPlayer(
              look: look,
              form: form,
              cover: cover,
              header: header,
              insets: insets,
            );
    },
  );
}

/// [page] with [over], such as the lyrics, fading in on top of it. The page
/// stays built under it, at rest.
class LookCovered extends StatefulWidget {
  const LookCovered({
    super.key,
    required this.covered,
    required this.over,
    required this.page,
  });

  final bool covered;
  final WidgetBuilder over;
  final Widget page;

  @override
  State<LookCovered> createState() => _LookCoveredState();
}

class _LookCoveredState extends State<LookCovered>
    with SingleTickerProviderStateMixin {
  late final _fade = AnimationController(
    vsync: this,
    value: widget.covered ? 1 : 0,
  )..addStatusListener(_settled);

  /// As last built while it covered the page, which it fades out as.
  Widget? _over;

  void _settled(AnimationStatus status) {
    if (status.isCompleted || status.isDismissed) setState(() {});
  }

  @override
  void didUpdateWidget(LookCovered old) {
    super.didUpdateWidget(old);
    if (widget.covered == old.covered) return;
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration(milliseconds: 220), Curves.easeOut),
    );
    final to = widget.covered ? 1.0 : 0.0;
    if (motion.duration == Duration.zero) {
      _fade.value = to;
    } else {
      _fade.animateTo(to, duration: motion.duration, curve: motion.curve);
    }
  }

  @override
  void dispose() {
    _fade.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final whole = widget.covered && _fade.isCompleted;
    if (widget.covered) {
      _over = Builder(builder: widget.over);
    } else if (_fade.isDismissed) {
      _over = null;
    }
    return Stack(
      fit: StackFit.expand,
      children: [
        Visibility(
          visible: !whole,
          maintainState: true,
          child: ExcludeSemantics(
            excluding: widget.covered,
            child: ExcludeFocus(excluding: widget.covered, child: widget.page),
          ),
        ),
        if (_over case final over?)
          IgnorePointer(
            ignoring: !widget.covered,
            child: FadeTransition(
              opacity: _fade.drive(
                Animatable<double>.fromCallback(
                  (t) => math.max(0, math.min(1, t)),
                ),
              ),
              child: over,
            ),
          ),
      ],
    );
  }
}
