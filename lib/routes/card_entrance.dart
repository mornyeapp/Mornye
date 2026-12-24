import 'package:material_ui/material_ui.dart';

/// The first trip from a tapped card to its page. Lists can defer work
/// beyond the viewport without listening to every frame or a later pop.
class CardEntrance extends InheritedWidget {
  const CardEntrance({super.key, required this.opening, required super.child});

  final bool opening;

  static bool openingOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CardEntrance>()?.opening ??
      false;

  @override
  bool updateShouldNotify(CardEntrance oldWidget) =>
      opening != oldWidget.opening;
}
