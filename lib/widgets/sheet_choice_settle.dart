import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/settings_group.dart'
    show materialRefreshedLayout;
import 'package:mornye/widgets/sheet_pages.dart' show SheetPageScope;

/// Whether the sheet [context] is in is open, and the page it is on is the
/// one on show. What closes a sheet a moment after a choice asks first: the
/// person may have gone back to the menu meanwhile.
bool sheetPageOnShow(BuildContext context) {
  if (ModalRoute.of(context)?.isActive == false) return false;
  final scope = context.getInheritedWidgetOfExactType<SheetPageScope>();
  return scope == null || scope.pages.depth == scope.depth;
}

/// Lets a choice in a sheet show before the sheet closes. In the Material
/// style at any size [settleThen] waits for the chosen row's mark to settle
/// on the effects spring, so the selection is seen moving; in Mornye, on a
/// television and with reduced motion it runs at once. Taps while it waits
/// are ignored.
mixin SheetChoiceSettle<T extends StatefulWidget> on State<T>, TickerProvider {
  /// Made on the first choice, so a sheet nobody picks from has no ticker.
  AnimationController? _settle;

  /// Whether a choice is showing before the sheet closes.
  bool get choiceSettling => _settle?.isAnimating ?? false;

  /// Applies [show] (the state change that marks the choice), then runs
  /// [done] once it has shown; a sheet closed meanwhile skips it. Where the
  /// choice does not wait, [show] is left out and [done] runs at once.
  void settleThen(VoidCallback done, {VoidCallback? show}) {
    if (choiceSettling) return;
    final motion = AppMotion.effects(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    if (!materialRefreshedLayout(context) || motion.duration == Duration.zero) {
      done();
      return;
    }
    if (show != null) setState(show);
    final controller = _settle ??= AnimationController(vsync: this);
    controller
      ..duration = motion.duration
      ..forward(from: 0).whenCompleteOrCancel(() {
        if (mounted && sheetPageOnShow(context)) done();
      });
  }

  @override
  void dispose() {
    _settle?.dispose();
    super.dispose();
  }
}
