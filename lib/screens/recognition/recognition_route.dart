import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/music_recognition_screen.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/settings_group.dart';

/// Whether Identify Song is the moving page: the Material style on phones
/// and tablets.
bool recognitionMoves(BuildContext context) =>
    materialRefreshedLayout(context) && !isDesktopPlatform;

/// The way in that starts at a microphone button. The page draws it itself,
/// from [animation], so that its shape can leave the button.
class RecognitionRoute<T> extends PageRoute<T> with SteadyStartRoute<T> {
  RecognitionRoute({
    required this.origin,
    required this.still,
    required this.builder,
  });

  /// The button on the screen.
  final Rect origin;

  /// Reduced motion.
  final bool still;
  final WidgetBuilder builder;

  @override
  Color? get barrierColor => null;

  @override
  String? get barrierLabel => null;

  @override
  bool get maintainState => true;

  @override
  Duration get transitionDuration => still
      ? Duration.zero
      : MotionPace.duration(const Duration(milliseconds: 1020));

  @override
  Duration get reverseTransitionDuration => still
      ? Duration.zero
      : MotionPace.duration(const Duration(milliseconds: 760));

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => Semantics(
    scopesRoute: true,
    explicitChildNodes: true,
    child: builder(context),
  );
}

Route<String>? _open;

/// Opens Identify Song and returns the words to search for, if the person
/// asks for a song that is not in Mornye. [from] is the microphone button.
Future<String?> openMusicRecognition(
  BuildContext context, {
  bool listenOnOpen = true,
  BuildContext? from,
}) async {
  // A shortcut can ask again while the page is there.
  if (_open?.isActive ?? false) return null;
  Widget page(BuildContext _) =>
      MusicRecognitionScreen(listenOnOpen: listenOnOpen);
  final moves = recognitionMoves(context);
  final box = from?.findRenderObject();
  final origin = moves && box is RenderBox && box.attached && box.hasSize
      ? box.localToGlobal(Offset.zero) & box.size
      : null;
  final screen = Offset.zero & MediaQuery.sizeOf(context);
  final route = _open = origin != null && screen.contains(origin.center)
      ? RecognitionRoute<String>(
          origin: origin,
          still: MediaQuery.disableAnimationsOf(context),
          builder: page,
        )
      : SteadyPageRoute<String>(builder: page);
  // The moving page covers the navigation bar and the mini player.
  return Navigator.of(context, rootNavigator: moves).push(route);
}
