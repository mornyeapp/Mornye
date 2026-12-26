import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderListenable;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/cached_cover_image.dart';
import 'package:mornye/widgets/expressive_pressable.dart';

/// Starts what the page of a book or show reads as the finger lands on its
/// tile, so the page opens with its cover, figure and rows in place.
class SpokenPress extends ConsumerStatefulWidget {
  const SpokenPress({
    super.key,
    this.cover,
    required this.reads,
    required this.child,
  });

  /// The cover's file; a web picture is left to the page.
  final String? cover;

  /// What the page watches.
  final List<ProviderListenable<Object?>> Function() reads;

  final Widget child;

  @override
  ConsumerState<SpokenPress> createState() => _SpokenPressState();
}

class _SpokenPressState extends ConsumerState<SpokenPress> {
  // Held past the press: the page takes them over once it is there.
  var _held = const <ProviderSubscription<Object?>>[];

  void _pressed(bool down) {
    if (!down) return;
    final before = _held;
    _held = [
      for (final read in widget.reads())
        ref.listenManual(read, (_, _) {}, onError: (_, _) {}),
    ];
    for (final read in before) {
      read.close();
    }
  }

  @override
  Widget build(BuildContext context) => AlbumCoverPress(
    source: widget.cover,
    child: PressTracker(onHighlightChanged: _pressed, child: widget.child),
  );
}
