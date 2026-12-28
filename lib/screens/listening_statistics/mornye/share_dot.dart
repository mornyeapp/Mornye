import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/listening_statistics/mornye/listening_look.dart';

/// The color of a share beside its name.
class ShareDot extends StatelessWidget {
  const ShareDot({super.key, required this.share, this.size = 10});

  final int share;
  final double size;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: ShareTones.of(context)[share],
      shape: BoxShape.circle,
    ),
    child: SizedBox.square(dimension: size),
  );
}
