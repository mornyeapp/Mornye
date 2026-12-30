import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/settings/places/pictures/app_pictures.dart';
import 'package:mornye/screens/settings/places/pictures/appearance_pictures.dart';
import 'package:mornye/screens/settings/places/pictures/download_pictures.dart';
import 'package:mornye/screens/settings/places/pictures/library_pictures.dart';
import 'package:mornye/screens/settings/places/pictures/lock_pictures.dart';
import 'package:mornye/screens/settings/places/pictures/lyrics_pictures.dart';
import 'package:mornye/screens/settings/places/pictures/outside_pictures.dart';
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
class PlacePictures {
  final PictureCanvas _kit = PictureCanvas();
  late final AppearancePictures _appearance = AppearancePictures(_kit);
  late final PlaybackPictures _playback = PlaybackPictures(_kit);
  late final LyricsPictures _lyrics = LyricsPictures(_kit);
  late final LibraryPictures _library = LibraryPictures(_kit);
  late final DownloadPictures _downloads = DownloadPictures(_kit);
  late final AppPictures _app = AppPictures(_kit);
  late final OutsidePictures _outside = OutsidePictures(_kit);
  late final LockPictures _lock = LockPictures(_kit);

  // Springs are aimed while painting, so a change needs a few more frames
  // before it is known whether anything moves.
  static const _look = 3;
  int _awake = _look;

  /// A newly visible part can aim a spring on its first paint, even if the
  /// underlying settings have not changed.
  void watchNextPaint() => _awake = _look;

  PictureLook get look => _kit.look;

  @visibleForTesting
  double get pictureTime => _kit.now;

  set look(PictureLook value) {
    if (value == _kit.look) return;
    _kit.look = value;
    watchNextPaint();
  }

  PictureFacts get facts => _kit.facts;

  set facts(PictureFacts value) {
    if (identical(value, _kit.facts) || value == _kit.facts) return;
    _kit.facts = value;
    watchNextPaint();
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
  /// [tile] and [head] give the unpressed sizes for pictures that reflow.
  void paint(
    Canvas canvas,
    SettingsPart part,
    Rect room, {
    required double open,
    required Color ground,
    required Color onGround,
    Size? tile,
    Size? head,
    double visibleBottom = double.infinity,
    double opacity = 1,
  }) {
    if (room.width < 24 || room.height < 24 || opacity < .01) return;
    _kit
      ..canvas = canvas
      ..visibleBottom = visibleBottom
      ..onGround = onGround
      ..type.dress(look);
    canvas.save();
    final t = open.clamp(0.0, 1.0);
    _kit.faded(opacity, () => _draw(part, room, t, tile, head));
    canvas.restore();
  }

  void _draw(
    SettingsPart part,
    Rect room,
    double t,
    Size? tile,
    Size? head,
  ) => switch (part) {
    SettingsPart.theme => _appearance.theme(room, t),
    SettingsPart.layout => _appearance.layout(room, t),
    SettingsPart.text => _appearance.text(room, t),
    SettingsPart.player => _appearance.player(room, t),
    SettingsPart.lock => _lock.lock(room, t),
    SettingsPart.sound => _playback.sound(room, t, tile: tile, head: head),
    SettingsPart.upNext => _playback.upNext(room, t, tile: tile, head: head),
    SettingsPart.controls => _playback.controls(room, t),
    SettingsPart.output => _playback.output(room, t),
    SettingsPart.reading => _lyrics.reading(room, t, tile: tile, head: head),
    SettingsPart.language => _lyrics.language(room, t),
    SettingsPart.sources => _lyrics.sources(room, t),
    SettingsPart.folders => _library.folders(room, t),
    SettingsPart.network => _library.network(room, t),
    SettingsPart.devices => _library.devices(room, t),
    SettingsPart.spoken => _library.spoken(room, t),
    SettingsPart.quality => _downloads.quality(room, t, tile: tile, head: head),
    SettingsPart.extensions => _downloads.extensions(room, t),
    SettingsPart.files => _downloads.files(room, t, tile: tile, head: head),
    SettingsPart.tags => _downloads.tags(room, t, head: head),
    SettingsPart.storage => _app.storage(room, t, tile: tile, head: head),
    SettingsPart.general => _app.general(room, t),
    SettingsPart.outside => _outside.outside(room, t),
    SettingsPart.backup => _app.backup(room, t),
    SettingsPart.accounts => _app.accounts(room, t),
    SettingsPart.about => _app.about(room, t),
  };

  // A hidden Settings tab can retain its paragraphs and the image of
  // moving words. Let the next paint recreate just what is visible.
  void clearTextCache() {
    _kit.type.clear();
    _appearance.clear();
    _lock.clear();
  }

  void dispose() {
    _kit.dispose();
    _appearance.clear();
    _lock.clear();
  }
}
