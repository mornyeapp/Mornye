import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoActivityIndicator;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';

/// Indeterminate loading only. Downloads/analysis keep their real progress.
class AppLoadingIndicator extends StatelessWidget {
  const AppLoadingIndicator({
    super.key,
    this.size = 32,
    this.color,
    this.semanticLabel,
    this.strokeWidth = 3,
  });

  final double size;
  final Color? color;
  final String? semanticLabel;

  /// Kept for existing callers. Both solid indicators size from [size].
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    final animate = !MediaQuery.disableAnimationsOf(context);
    return SizedBox.square(
      dimension: size,
      child: !context.isMornye
          ? TickerMode(
              // Freeze the morph without announcing a fictitious 0% progress.
              enabled: animate,
              child: RepaintBoundary(
                child: LoadingIndicator(
                  color: color,
                  semanticsLabel: semanticLabel,
                ),
              ),
            )
          : Semantics(
              label: semanticLabel,
              child: CupertinoActivityIndicator(
                radius: (size / 2).clamp(5.0, 20.0),
                color: color,
                animating: animate && TickerMode.valuesOf(context).enabled,
              ),
            ),
    );
  }
}
