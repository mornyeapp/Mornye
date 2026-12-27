import 'package:flutter/widgets.dart';

/// Marks the cover of a computer's player, so that a page can have a cover
/// come out of it.
class PlayerCoverSpot extends StatefulWidget {
  const PlayerCoverSpot({super.key, required this.child});

  final Widget child;

  static _PlayerCoverSpotState? _last;

  /// The middle of the cover on the screen, null while no player shows.
  static Offset? get middle {
    final box = _last?.context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    return box.localToGlobal(box.size.center(Offset.zero));
  }

  @override
  State<PlayerCoverSpot> createState() => _PlayerCoverSpotState();
}

class _PlayerCoverSpotState extends State<PlayerCoverSpot> {
  @override
  void initState() {
    super.initState();
    PlayerCoverSpot._last = this;
  }

  @override
  void dispose() {
    if (PlayerCoverSpot._last == this) PlayerCoverSpot._last = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
