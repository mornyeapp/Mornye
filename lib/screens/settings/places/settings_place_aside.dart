import 'package:material_ui/material_ui.dart';

/// A page that takes the room of a place's options while its picture stays,
/// such as what one phone may do.
@immutable
class SettingsAside {
  const SettingsAside({
    required this.key,
    required this.title,
    required this.back,
    required this.slivers,
  });

  final Key key;
  final WidgetBuilder title;

  /// The name of the button that leaves it.
  final String back;
  final List<Widget> Function(BuildContext context) slivers;
}

/// Offered by a place of Settings on a computer to the options in it.
class SettingsPlaceAside extends InheritedWidget {
  const SettingsPlaceAside({
    super.key,
    required this.open,
    required this.close,
    required super.child,
  });

  final ValueChanged<SettingsAside> open;
  final VoidCallback close;

  static SettingsPlaceAside? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<SettingsPlaceAside>();

  @override
  bool updateShouldNotify(SettingsPlaceAside oldWidget) => false;
}
