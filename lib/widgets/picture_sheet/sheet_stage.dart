import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/stage_clock.dart';
import 'package:mornye/theme/material_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/picture_sheet/sheet_pen.dart';
import 'package:mornye/widgets/settings_group.dart' show materialPhoneLayout;

/// The living picture of a sheet, in whatever room it is given.
class SheetStage extends StatefulWidget {
  const SheetStage({
    super.key,
    required this.picture,
    this.moment = SheetMoment.offer,
    this.progress,
    this.underHandle = false,
  });

  final SheetPicture picture;
  final SheetMoment moment;

  /// How much of the work is done, null while that is not known.
  final double? progress;
  final bool underHandle;

  @override
  State<SheetStage> createState() => _SheetStageState();
}

class _SheetStageState extends State<SheetStage> with TickerProviderStateMixin {
  final _pen = SheetPen();
  final _frame = _Frame();
  // Everything that moves is a spring or the drift, so nothing has to run on.
  late final _clock = StageClock(this, _tick, settleSeconds: 0);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final theme = Theme.of(context);
    final phone = materialPhoneLayout(context);
    _pen.look = PictureLook(
      scheme: theme.colorScheme,
      fontFamily: theme.textTheme.bodyMedium?.fontFamily,
      computer: isDesktopPlatform,
      tablet: !phone && !isDesktopPlatform,
      still: !MaterialMotionScope.allows(context, MaterialMotionTier.mid),
      textDirection: Directionality.of(context),
    );
  }

  StagePace _tick(double seconds) {
    _pen.step(seconds, 1);
    _frame.tell();
    return _pen.isBusy ? StagePace.moving : StagePace.idle;
  }

  @override
  void dispose() {
    _clock.dispose();
    _frame.dispose();
    _pen.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _pen
      ..show(widget.moment)
      ..progress = widget.progress
      ..phone = widget.underHandle;
    final child = RepaintBoundary(
      child: CustomPaint(
        painter: _StagePainter(_pen, widget.picture, _frame),
        size: Size.infinite,
      ),
    );
    return ExcludeSemantics(
      child: LayoutBuilder(
        builder: (context, constraints) {
          // A full page folds the picture away only in portrait. Keep moving
          // through the fold and reuse the painter as the frame resizes.
          _clock
            ..sync(
              context,
              enabled:
                  !_pen.look.still && SheetPen.hasRoom(constraints.biggest),
            )
            ..wake();
          return child;
        },
      ),
    );
  }
}

class _Frame extends ChangeNotifier {
  void tell() => notifyListeners();
}

class _StagePainter extends CustomPainter {
  _StagePainter(this.pen, this.picture, Listenable frame)
    : super(repaint: frame);

  final SheetPen pen;
  final SheetPicture picture;

  @override
  void paint(Canvas canvas, Size size) => pen.draw(picture, canvas, size);

  // Built anew only when the sheet has something new to say.
  @override
  bool shouldRepaint(_StagePainter oldDelegate) => true;
}
