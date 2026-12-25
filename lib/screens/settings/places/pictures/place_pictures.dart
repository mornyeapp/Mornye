import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/settings/places/pictures/app_pictures.dart';
import 'package:mornye/screens/settings/places/pictures/appearance_pictures.dart';
import 'package:mornye/screens/settings/places/pictures/download_pictures.dart';
import 'package:mornye/screens/settings/places/pictures/library_pictures.dart';
import 'package:mornye/screens/settings/places/pictures/lyrics_pictures.dart';
import 'package:mornye/screens/settings/places/pictures/picture_canvas.dart';
import 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
import 'package:mornye/screens/settings/places/pictures/picture_look.dart';
import 'package:mornye/screens/settings/places/pictures/playback_pictures.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';

export 'package:mornye/screens/settings/places/pictures/picture_facts.dart';
export 'package:mornye/screens/settings/places/pictures/picture_look.dart';

/// All the pictures of Settings, with the springs, shapes, covers and words
/// they share. One lives while Settings is on screen; it paints every tile
/// and the page's head.
///
/// It tells its listeners when a cover has loaded, so that a still page can
/// be painted again.
class PlacePictures extends ChangeNotifier {
  PlacePictures();

  late final PictureCanvas _kit = PictureCanvas(_changed);
  late final AppearancePictures _appearance = AppearancePictures(_kit);
  late final PlaybackPictures _playback = PlaybackPictures(_kit);
  late final LyricsPictures _lyrics = LyricsPictures(_kit);
  late final LibraryPictures _library = LibraryPictures(_kit);
  late final DownloadPictures _downloads = DownloadPictures(_kit);
  late final AppPictures _app = AppPictures(_kit);
  bool _disposed = false;

  // Springs are aimed while painting, so a change needs a few more frames
  // before it is known whether anything moves.
  static const _look = 3;
  int _awake = _look;

  PictureLook get look => _kit.look;

  set look(PictureLook value) {
    if (value == _kit.look) return;
    _kit.look = value;
    _awake = _look;
  }

  PictureFacts get facts => _kit.facts;

  set facts(PictureFacts value) {
    if (identical(value, _kit.facts) || value == _kit.facts) return;
    _kit.facts = value;
    _kit.covers.keep([
      for (final song in value.songs) ?song.cover,
      ...value.spokenCovers,
    ]);
    _awake = _look;
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Moves everything on by [seconds]. [drift] is how much of the endless
  /// motion runs, 0 to 1.
  void step(double seconds, {double drift = 1}) {
    if (_awake > 0) _awake--;
    final by = look.still ? double.infinity : seconds;
    _kit.step(seconds, drift);
    _downloads.step(by);
    _app.step(by);
  }

  /// Whether something still moves to its place, so that a frame is needed
  /// even without drift.
  bool get isSettling =>
      _awake > 0 || _kit.isSettling || _downloads.isSettling || _app.isSettling;

  /// Draws [part]'s picture in [room], a tile at [open] 0 and a page's head
  /// at 1. The caller has clipped to its own box and painted the [ground].
  void paint(
    Canvas canvas,
    SettingsPart part,
    Rect room, {
    required double open,
    required Color ground,
    required Color onGround,
    double opacity = 1,
  }) {
    if (room.width < 24 || room.height < 24 || opacity < .01) return;
    _kit
      ..canvas = canvas
      ..onGround = onGround
      ..type.dress(look);
    canvas.save();
    _kit.faded(opacity, () => _pictureOf(part)(room, open.clamp(0.0, 1.0)));
    canvas.restore();
  }

  void Function(Rect room, double open) _pictureOf(SettingsPart part) =>
      switch (part) {
        SettingsPart.theme => _appearance.theme,
        SettingsPart.layout => _appearance.layout,
        SettingsPart.text => _appearance.text,
        SettingsPart.player => _appearance.player,
        SettingsPart.sound => _playback.sound,
        SettingsPart.upNext => _playback.upNext,
        SettingsPart.controls => _playback.controls,
        SettingsPart.output => _playback.output,
        SettingsPart.reading => _lyrics.reading,
        SettingsPart.language => _lyrics.language,
        SettingsPart.sources => _lyrics.sources,
        SettingsPart.folders => _library.folders,
        SettingsPart.network => _library.network,
        SettingsPart.devices => _library.devices,
        SettingsPart.spoken => _library.spoken,
        SettingsPart.quality => _downloads.quality,
        SettingsPart.extensions => _downloads.extensions,
        SettingsPart.files => _downloads.files,
        SettingsPart.tags => _downloads.tags,
        SettingsPart.storage => _app.storage,
        SettingsPart.general => _app.general,
        SettingsPart.backup => _app.backup,
        SettingsPart.accounts => _app.accounts,
        SettingsPart.about => _app.about,
      };

  @override
  void dispose() {
    _disposed = true;
    _kit.dispose();
    super.dispose();
  }
}
