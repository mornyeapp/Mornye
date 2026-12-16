import 'package:flutter/widgets.dart';

/// A landscape pane's controls in a short window, as a phone on its side:
/// scaled down to the pane instead of scrolled, so no control is cut off.
class PlayerFittedPane extends StatelessWidget {
  const PlayerFittedPane({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, pane) => Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: SizedBox(
          width: pane.maxWidth,
          child: Column(mainAxisSize: MainAxisSize.min, children: children),
        ),
      ),
    ),
  );
}
