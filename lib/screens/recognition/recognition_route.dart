import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/music_recognition_screen.dart';
import 'package:mornye/screens/recognition/mornye/identify_route.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/theme/page_transitions.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/motion/material_motion_route.dart';
import 'package:mornye/widgets/settings_group.dart';

/// Whether Identify Song is the moving page: the Material style everywhere
/// but on a television.
bool recognitionMoves(BuildContext context) => materialRefreshedLayout(context);

/// The way in that starts at a microphone button. The page draws it itself,
/// from [animation], so that its shape can leave the button.
class RecognitionRoute<T> extends MaterialMotionRoute<T> {
  RecognitionRoute({required Rect origin, this.find, required this.builder})
    : _origin = origin;

  /// Finds the button again, which a resized window has moved.
  final Rect? Function()? find;

  Rect _origin;

  /// The button, in the navigator's box.
  Rect get origin => _origin = find?.call() ?? _origin;

  final WidgetBuilder builder;

  @override
  Duration get openingTime =>
      MotionPace.duration(const Duration(milliseconds: 1020));

  @override
  Duration get closingTime =>
      MotionPace.duration(const Duration(milliseconds: 760));

  @override
  Widget buildContent(BuildContext context) => builder(context);
}

Route<String>? _open;

/// Opens Identify Song and returns the words to search for, if the person
/// asks for a song that is not in Mornye. [from] is the microphone button.
Future<String?> openMusicRecognition(
  BuildContext context, {
  bool listenOnOpen = true,
  BuildContext? from,
}) async {
  if (context.isMornye && !isAndroidTv) {
    return openIdentify(
      context,
      page: MusicRecognitionScreen(listenOnOpen: listenOnOpen),
      from: from,
    );
  }
  final moves = recognitionMoves(context);
  // The moving page covers a phone's navigation bar and mini player. A
  // computer opens it beside the sidebar, as every page there.
  final navigator = Navigator.of(
    context,
    rootNavigator: moves && !isDesktopPlatform,
  );
  if (_open case final open? when open.isActive) {
    // A shortcut can ask again while the page is there.
    final elsewhere = moves && isDesktopPlatform && open.navigator != navigator;
    if (!elsewhere) return null;
    // One microphone serves one page: the one in another tab closes.
    open.navigator?.removeRoute(open);
  }
  Widget page(BuildContext _) =>
      MusicRecognitionScreen(listenOnOpen: listenOnOpen);
  Rect? find() {
    if (from == null || !from.mounted) return null;
    final box = from.findRenderObject();
    final pages = navigator.context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return null;
    if (pages is! RenderBox || !pages.attached) return null;
    Offset place(Offset corner) =>
        pages.globalToLocal(box.localToGlobal(corner));
    return Rect.fromPoints(
      place(Offset.zero),
      place(box.size.bottomRight(Offset.zero)),
    );
  }

  final origin = moves ? find() : null;
  final screen = Offset.zero & MediaQuery.sizeOf(context);
  final route = _open = origin != null && screen.contains(origin.center)
      ? RecognitionRoute<String>(
          origin: origin,
          find: isDesktopPlatform ? find : null,
          builder: page,
        )
      : SteadyPageRoute<String>(builder: page);
  return navigator.push(route);
}
