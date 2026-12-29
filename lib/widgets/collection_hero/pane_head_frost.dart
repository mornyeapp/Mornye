import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/collection_hero/hero_scope.dart';
import 'package:mornye/widgets/top_bar_frost.dart';

/// Gives a head pinned over the songs of a [CollectionForm.pane], as the
/// names of a table's columns, one frost with the bar above it. [builder]
/// gets it to lay under the head in a stack that does not clip; it gets null
/// where the head keeps a solid ground, as without blur.
class PaneHeadFrost extends StatelessWidget {
  const PaneHeadFrost({super.key, required this.builder});

  final Widget Function(BuildContext context, Widget? frost) builder;

  @override
  Widget build(BuildContext context) {
    if (collectionFormOf(context) != CollectionForm.pane) {
      return builder(context, null);
    }
    final above =
        MediaQuery.paddingOf(context).top +
        kToolbarHeight +
        CollectionColumns.barGap;
    return BarBlurBuilder(
      builder: (context, blur) => builder(
        context,
        !blur
            ? null
            : PositionedDirectional(
                // Rows light up a little past the sides of the head.
                start: -12,
                end: -12,
                top: -above,
                bottom: 0,
                child: const IgnorePointer(child: TopBarFrost(toFoot: true)),
              ),
      ),
    );
  }
}
