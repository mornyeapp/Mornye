import 'package:flutter/widgets.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// A cover the pointer is on, itself or by one of its songs.
typedef PointedCover = ({Object cover, bool onCover});

/// Ties the songs of a playlist to the covers at its head on a computer: the
/// pointer on a song lights its cover, and on a cover marks its songs.
class CollectionLink extends StatefulWidget {
  const CollectionLink({super.key, required this.child});

  final Widget child;

  /// What the pointer is on, or null where nothing is tied together.
  static ValueNotifier<PointedCover?>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Link>()?.pointed;

  /// Follows the pointer onto [cover] and off it.
  static void point(
    ValueNotifier<PointedCover?>? link,
    Object? cover, {
    required bool on,
    bool onCover = false,
  }) {
    if (link == null || cover == null) return;
    if (on) {
      link.value = (cover: cover, onCover: onCover);
    } else if (link.value case final now?
        when now.cover == cover && now.onCover == onCover) {
      link.value = null;
    }
  }

  @override
  State<CollectionLink> createState() => _CollectionLinkState();
}

/// A row that leaves with the page still says so afterwards.
class _Pointed extends ValueNotifier<PointedCover?> {
  _Pointed() : super(null);

  bool _gone = false;

  @override
  set value(PointedCover? value) {
    if (!_gone) super.value = value;
  }

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}

class _CollectionLinkState extends State<CollectionLink> {
  final _pointed = _Pointed();

  @override
  void dispose() {
    _pointed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => isDesktopPlatform
      ? _Link(pointed: _pointed, child: widget.child)
      : widget.child;
}

class _Link extends InheritedWidget {
  const _Link({required this.pointed, required super.child});

  final ValueNotifier<PointedCover?> pointed;

  @override
  bool updateShouldNotify(_Link oldWidget) => pointed != oldWidget.pointed;
}
