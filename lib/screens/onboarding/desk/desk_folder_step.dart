import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/onboarding/desk/desk_step.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/screens/onboarding/steps/folder_step.dart';
import 'package:mornye/services/extension_storage_service.dart';
import 'package:mornye/widgets/desktop/library_drop_target.dart';
import 'package:mornye/widgets/extension_storage_setting.dart';

/// A folder dragged onto the window goes into the big one, which opens,
/// takes it in and shows what was inside.
class DeskFolderStep extends FolderStep with DeskStep {
  DeskFolderStep(super.host, super.setup) : _setup = setup;

  static const _ink = Color(0xFF38130A);
  static const _light = Color(0xFFFFD3BD);
  static const _covers = [
    [4, 9, 6],
    [8, 10, 5],
  ];

  /// The blocks of the town from left to right, rising toward the folder.
  static const _heights = [
    70.0, 96.0, 58.0, 84.0, 110.0, 74.0, 150.0, 236.0, //
    290.0, 200.0, 330.0, 270.0, 350.0, 232.0, 300.0, 254.0,
  ];
  static const _roofs = [
    '', 'dome', '', 'tent', '', 'ball', 'dome', 'tent', //
    '', 'dome', 'tent', '', 'ball', 'tent', '', 'dome',
  ];

  final OnboardingSetup _setup;
  final _open = StageSpring(0, stiffness: 130, damping: .55);
  final _jolt = StageSpring(0, stiffness: 300, damping: .3);

  /// 1 while a folder is held over the window or on its way in.
  final _take = StageSpring(0, stiffness: 160, damping: .75);
  final _town = <StageSpring>[];

  // The page is drawn a moment before it is entered.
  late _Shown _shown = _chosen();
  bool _swaps = false;
  double _changedAt = 0;
  bool _settled = false;

  /// The headline of the folder rolls from one line to the next.
  late String _line = _shown.name;
  late String _formerLine = _line;
  double _lineAt = -9;
  double _counted = 0;
  StreamSubscription<int>? _counting;

  /// Someone holds a folder over the window.
  bool _held = false;

  /// The disk is asked what was dropped.
  bool _checking = false;
  _Carried? _carried;
  bool _busy = false;
  double _emptyAt = -99;

  /// The step shows once by itself how a folder is dropped.
  bool _touched = false;
  bool _showed = false;

  @override
  double get controlsHeight =>
      ExtensionStorageService.supportsUnsecuredStorage ? 188 : 122;

  double get _half => _swaps ? .26 : .35;
  bool get _isHeld => _held || (_carried != null && _carried!.goesAt == null);

  _Shown _chosen() => _Shown(
    _setup.folder,
    nameOf(_setup.folder),
    _setup.folder != null && _setup.folderIsOwnChoice ? 1 : 0,
  );

  @override
  void enter() {
    _held = false;
    _carried = null;
    _shown = _chosen();
    _line = _formerLine = _shown.name;
    _lineAt = -9;
    _swaps = false;
    _settled = false;
    _changedAt = stage.now + .1;
    _open.jump(0);
    _showed = false;
    _touched |= _setup.folderIsOwnChoice;
    _count();
  }

  @override
  void close() {
    super.close();
    unawaited(_counting?.cancel());
    _counting = null;
  }

  @override
  void dispose() {
    unawaited(_counting?.cancel());
    super.dispose();
  }

  @override
  bool get isDone => super.isDone && !_checking;
  @override
  void complete() {
    if (!_checking) super.complete();
  }

  /// Setup is stored right after this, so a folder still on its way in is
  /// taken at once.
  @override
  void leave() {
    _touched = true;
    final folders = _carried?.folders;
    if (folders == null) return;
    _carried = null;
    unawaited(_setup.takeFolders(folders));
  }

  void _count() {
    _counted = 0;
    unawaited(_counting?.cancel());
    final shown = _shown;
    if (shown.folder == null) return;
    _counting = _setup.countSongs().listen((songs) {
      shown.songs = songs;
      if (stage.still) host.refresh();
    }, onError: (_) {});
  }

  void _show(_Shown shown) {
    _shown = shown;
    _swaps = true;
    _settled = false;
    _changedAt = stage.now;
    _counted = 0;
  }

  @override
  void update() {
    final folder = _setup.folder;
    if (folder != _shown.folder && !_shown.isSample) {
      _show(_chosen());
      _count();
      host.refresh();
    }
    if (!_touched && !stage.still && !stage.isRead && leaving == 0) {
      _demonstrate();
    }
    _moveCarried();
    final since = stage.now - _changedAt;
    final settled = since > _half || stage.still;
    if (settled && !_settled) {
      _settled = true;
      _jolt.velocity = 5;
    }
    _take
      ..target = _held || _carried != null ? 1 : 0
      ..step(stage.frame);
    _open
      ..target =
          (_shown.folder == null && !_shown.isSample
              ? 0
              : settled
              ? 1
              : .2) +
          (_isHeld ? .3 : 0)
      ..step(stage.frame);
    _jolt.step(stage.frame);
    if (settled) {
      final songs = _shown.songs.toDouble();
      _counted = stage.still || (songs - _counted).abs() < .5
          ? songs
          : _counted + (songs - _counted) * (1 - math.exp(-stage.frame * 4));
    }
    final line = _isHeld || _carried != null
        ? l10n.onboardingFolderDrop
        : _shown.name;
    if (line != _line) {
      _formerLine = _line;
      _line = line;
      _lineAt = stage.now;
    }
    for (final (i, spring) in _town.indexed) {
      spring
        ..target = stage.still || time > .06 + (_town.length - i) * .03
            ? _heightAt(i)
            : 0
        ..step(stage.frame);
    }
  }

  /// Carries a folder in from the edge of the window, lets go of it, and
  /// brings the person's own one back.
  void _demonstrate() {
    if (_showed) {
      if (_shown.isSample && _carried == null && time > 8.6) {
        _touched = true;
        _show(_chosen());
        _count();
        host.refresh();
      }
      return;
    }
    if (time < 2.6) return;
    final along = smooth(segment(time, 2.6, 4));
    final at = Offset(
      mix(stage.width + 60, frame.x(330), along),
      mix(stage.height * .16, frame.y(250), along) -
          math.sin(along * math.pi) * 30,
    );
    (_carried ??= _Carried(l10n.onboardingSampleFolder, at)).at = at;
    if (time < 4.05) return;
    _showed = true;
    _carried!.letGo(stage.now);
  }

  void _moveCarried() {
    final carried = _carried;
    final goesAt = carried?.goesAt;
    if (carried == null) return;
    carried.size += (1 - carried.size) * (1 - math.exp(-stage.frame * 14));
    if (goesAt == null || (stage.now - goesAt < .36 && !stage.still)) return;
    _carried = null;
    _jolt.velocity = 9;
    final folders = carried.folders;
    if (folders == null) {
      _show(_Shown(null, carried.name, 1, isSample: true)..songs = 128);
    } else {
      unawaited(_setup.takeFolders(folders));
    }
  }

  // ---- a folder from outside

  @override
  bool get takesFolders => leaving == 0;

  /// Ends what the step shows by itself.
  void _stopShowing() {
    _touched = true;
    if (_carried?.folders == null) _carried = null;
    if (!_shown.isSample) return;
    _show(_chosen());
    _count();
  }

  @override
  void hold(Offset? at) {
    _stopShowing();
    _held = at != null;
  }

  @override
  void drop(List<String> paths, Offset at) => unawaited(_drop(paths, at));

  Future<void> _drop(List<String> paths, Offset at) async {
    _stopShowing();
    // It stays open until the disk has answered.
    _held = _checking = true;
    var folders = const <String>[];
    try {
      folders = await droppedMusicFolders(paths);
    } finally {
      _held = _checking = false;
    }
    host.refresh();
    if (folders.isEmpty) {
      _emptyAt = stage.now;
      return;
    }
    _carried = _Carried(nameOf(folders.first), at, folders: folders)
      ..size = 1
      ..letGo(stage.now);
  }

  Future<void> _choose(Future<void> Function() choose) async {
    if (_busy) return;
    _stopShowing();
    _busy = true;
    try {
      await choose();
    } finally {
      _busy = false;
    }
  }

  @override
  void pick() => _choose(_setup.chooseFolder);

  /// The arrows go between the folder of the app and an own one.
  @override
  bool move(int x, int y) {
    if (x + y < 0 && _setup.folderIsOwnChoice) {
      _choose(_setup.useDefaultFolder);
    }
    return true;
  }

  // ---- the picture

  int get _blocks => math.max(6, (stage.width / 86).round());
  double _heightAt(int i) =>
      _heights[(i / _town.length * _heights.length).floor().clamp(0, 15)] *
      (wide ? 1 : .6);

  @override
  void paintShapes(ShapeBrush brush) {
    final canvas = brush.canvas;
    brush.fill(
      const Color(0xFFFFCB2F),
      SoftShape.burst,
      frame.x(320),
      frame.y(116),
      (96 + _take.value * 70) *
          frame.scale *
          stage.rise(time, after: .12, stiffness: 120, damping: .6),
      stage.still ? 0 : stage.now * .1,
    );
    final count = _blocks;
    while (_town.length < count) {
      _town.add(
        StageSpring(0, stiffness: 80 + _town.length % 6 * 8, damping: .62),
      );
    }
    if (_town.length > count) _town.removeRange(count, _town.length);
    final width = stage.width / count;
    final base = wide ? stage.barTop - 26 : stage.height - 118;
    for (var i = 0; i < count; i++) {
      final height = _town[i].value;
      if (height < 1) continue;
      final x = i * width;
      final y = base - height;
      final middle = x + width / 2;
      final paint = Paint()
        ..color = i.isEven ? const Color(0xFFFF9566) : const Color(0xFFFF8A56);
      canvas.drawRect(Rect.fromLTWH(x, y, width + .6, height + 4), paint);
      switch (_roofs[(i / count * _roofs.length).floor()]) {
        case 'dome':
          canvas.drawCircle(Offset(middle, y + 1), width / 2, paint);
        case 'ball':
          canvas.drawCircle(Offset(middle, y - 27), 27, paint);
        case 'tent':
          canvas.drawPath(
            Path()
              ..moveTo(x, y + 1)
              ..lineTo(middle, y - 46)
              ..lineTo(x + width, y + 1)
              ..close(),
            paint,
          );
      }
    }
    canvas.drawRect(
      Rect.fromLTRB(-90, base, stage.width + 90, stage.height),
      Paint()..color = const Color(0xFFE65F26),
    );
  }

  double get _come => stage.rise(time, after: .02, stiffness: 120, damping: .6);
  double get _middle => 330 + (1 - _come) * 470 + _jolt.value * 5;

  @override
  void paintScene(ShapeBrush brush) {
    final canvas = brush.canvas;
    final y = _middle;
    canvas.drawPath(
      Path()
        ..moveTo(100, y - 106)
        ..relativeQuadraticBezierTo(0, -40, 40, -40)
        ..relativeLineTo(112, 0)
        ..relativeQuadraticBezierTo(20, 0, 32, 15)
        ..relativeLineTo(14, 17)
        ..relativeQuadraticBezierTo(10, 11, 25, 11)
        ..relativeLineTo(177, 0)
        ..relativeQuadraticBezierTo(40, 0, 40, 40)
        ..relativeLineTo(0, 206)
        ..relativeLineTo(-440, 0)
        ..close(),
      Paint()..color = const Color(0xFFA83A12),
    );
    if (_come > .5) _paintCovers(brush, y);
    _paintFlap(brush, y + 74);
  }

  void _paintCovers(ShapeBrush brush, double y) {
    final shown = _shown;
    if (shown.folder == null && !shown.isSample) return;
    final since = stage.now - _changedAt;
    final settled = since > _half || stage.still;
    if (!settled && !_swaps) return;
    // The ones before go in, then those of the new folder rise.
    final covers = _covers[settled ? shown.covers : 1 - shown.covers];
    for (final i in const [0, 2, 1]) {
      final out =
          (settled
              ? stage.rise(
                  since - _half,
                  after: .1 + i * .055,
                  stiffness: 170,
                  damping: .55,
                )
              : 1 - easeOut(since / _half)) *
          (1 - _take.value * .74);
      if (out <= .02) continue;
      final sway = stage.still
          ? 0.0
          : math.sin(stage.now * 1.1 + i + 1) * 3 * out;
      brush.canvas
        ..save()
        ..translate(
          320 + const [-112, 3, 114][i] * out.clamp(0.0, 1.4),
          y + 46 - (const [104, 160, 100][i] + 54) * out + sway,
        )
        ..rotate(const [-12, 1, 13][i] * out * math.pi / 180)
        ..scale(mix(.7, 1, out.clamp(0.0, 1.0)));
      brush.tile(covers[i], Offset.zero, 158, 28);
      brush.canvas.restore();
    }
  }

  static const _flap = Size(440, 236);

  /// The front leans toward the person as the folder opens.
  void _paintFlap(ShapeBrush brush, double middle) {
    final canvas = brush.canvas
      ..save()
      ..translate(320, middle + _flap.height / 2)
      ..transform(
        (Matrix4.identity()
              ..setEntry(3, 2, 1 / 1100)
              ..rotateX(26 * _open.value * math.pi / 180))
            .storage,
      )
      ..translate(-_flap.width / 2, -_flap.height);
    brush
      ..box(Offset.zero & _flap, 38, _light)
      ..icon(
        Icons.folder,
        Offset(_flap.width - 53, 56),
        38,
        _ink.withValues(alpha: .85),
      );
    final roll = _formerLine == _line
        ? 1.0
        : stage.rise(stage.now - _lineAt, stiffness: 260, damping: .8);
    canvas
      ..save()
      ..clipRect(const Rect.fromLTWH(34, 30, 318, 58));
    if (roll < .98) _paintLine(brush, _formerLine, 58 - roll * 56);
    _paintLine(brush, _line, 58 + (1 - roll) * 56);
    canvas.restore();
    brush.text(
      _note,
      const Offset(36, 94),
      size: 20,
      color: _ink,
      weight: FontWeight.w500,
      height: 1.3,
      maxWidth: 368,
      maxLines: 3,
    );
    canvas.restore();
  }

  String get _note {
    if (_isHeld || _carried != null) return l10n.onboardingFolderJoins;
    if (stage.now - _emptyAt < 3.5) return l10n.desktopDropNothingToImport;
    if (_shown.folder == null && !_shown.isSample) {
      return l10n.setupNoFolderPicked;
    }
    return _shown.songs == 0
        ? l10n.onboardingFolderReady
        : l10n.onboardingFolderSongs(math.max(1, _counted.round()));
  }

  void _paintLine(ShapeBrush brush, String line, double middle) {
    final size = stage.fitted(
      line,
      size: 44,
      least: 24,
      width: 314,
      color: _ink,
      tracking: -.03,
    );
    brush.text(
      line,
      Offset(36, middle),
      size: size ?? 24,
      color: _ink,
      weight: FontWeight.w700,
      tracking: -.03,
      maxWidth: 314,
      anchorY: .5,
    );
  }

  /// The folder on its way in, above everything else on the page.
  @override
  void paintOver(ShapeBrush brush) {
    final carried = _carried;
    if (carried == null || stage.still) return;
    final goesAt = carried.goesAt;
    final along = goesAt == null
        ? 0.0
        : smooth(segment(stage.now, goesAt, goesAt + .36));
    final from = desk.toScene(carried.at);
    final at = Offset(
      mix(from.dx, 320, along),
      mix(from.dy, _middle + 10, along * along) -
          math.sin(along * math.pi) * 34,
    );
    final opacity = goesAt == null
        ? 1.0
        : (segment(stage.now, goesAt + .36, goesAt) * 6).clamp(0.0, 1.0);
    final canvas = brush.canvas
      ..save()
      ..translate(at.dx, at.dy)
      ..rotate(along * 8 * math.pi / 180)
      ..scale(carried.size * (1 - .72 * along * along));
    if (opacity < .99) {
      canvas.saveLayer(
        const Rect.fromLTWH(-240, -80, 480, 180),
        Paint()..color = Colors.black.withValues(alpha: opacity),
      );
    }
    brush.icon(Icons.folder, Offset.zero, 88, const Color(0xFFFFCB2F));
    final label = stage.text(
      carried.name,
      size: 15,
      color: _light,
      maxWidth: 260,
    );
    brush.box(
      Rect.fromCenter(
        center: const Offset(0, 50),
        width: label.width + 26,
        height: 28,
      ),
      14,
      _ink,
    );
    label.paint(canvas, Offset(-label.width / 2, 50 - label.height / 2));
    if (carried.folders == null && goesAt == null) {
      canvas.drawPath(
        _arrow,
        Paint()
          ..color = Colors.black
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeJoin = StrokeJoin.round,
      );
      canvas.drawPath(_arrow, Paint()..color = Colors.white);
    }
    if (opacity < .99) canvas.restore();
    canvas.restore();
  }

  static final _arrow = Path()
    ..addPolygon(const [
      Offset(16, 12),
      Offset(16, 34),
      Offset(21.4, 28.9),
      Offset(24.8, 37.3),
      Offset(28.9, 35.6),
      Offset(25.5, 27.4),
      Offset(33, 27.4),
    ], true);

  // ---- the controls

  @override
  Widget build(BuildContext context) {
    final width = stage.columnWidth;
    final change = stage.text(
      l10n.onboardingFolderChange,
      size: 17,
      color: _ink,
      weight: FontWeight.w700,
    );
    final button = (change.width + 40).clamp(118.0, width * .42);
    return DeskControls(
      step: this,
      places: [
        Rect.fromLTWH(0, 0, width, 76),
        Rect.fromLTWH(6, 84, width - 6, 38),
        if (ExtensionStorageService.supportsUnsecuredStorage)
          Rect.fromLTWH(0, 130, width, 58),
      ],
      children: [
        Row(
          children: [
            Expanded(
              child: Material(
                color: _ink,
                borderRadius: const BorderRadius.horizontal(
                  left: Radius.circular(26),
                  right: Radius.circular(9),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Row(
                    children: [
                      const Icon(Icons.folder, size: 27, color: _light),
                      const SizedBox(width: 15),
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _fieldText(
                              l10n.onboardingFolderChosen,
                              size: 14.5,
                              weight: FontWeight.w500,
                              color: _light.withValues(alpha: .8),
                            ),
                            const SizedBox(height: 1),
                            _fieldText(
                              _pathOf(_setup.folder),
                              size: 19,
                              weight: FontWeight.w700,
                              color: _light,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 3),
            SizedBox(
              width: button,
              height: 76,
              child: StageButton(
                color: _light,
                ink: _ink,
                radius: const BorderRadius.horizontal(
                  left: Radius.circular(9),
                  right: Radius.circular(26),
                ),
                onPressed: pick,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        l10n.onboardingFolderChange,
                        maxLines: 1,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        Row(
          children: [
            const Icon(Icons.download, size: 21, color: _ink),
            const SizedBox(width: 10),
            Expanded(
              child: _fieldText(
                l10n.onboardingFolderDropHint,
                size: 16.5,
                weight: FontWeight.w500,
                color: _ink,
              ),
            ),
            if (_setup.folderIsOwnChoice)
              TextButton(
                onPressed: () => _choose(_setup.useDefaultFolder),
                style: TextButton.styleFrom(
                  foregroundColor: _ink,
                  minimumSize: const Size(48, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  textStyle: stage
                      .buttonFont(16)
                      .copyWith(fontWeight: FontWeight.w700),
                ),
                child: Text(l10n.setupUseDefault, maxLines: 1),
              ),
          ],
        ),
        if (ExtensionStorageService.supportsUnsecuredStorage)
          const FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: 460,
              child: ExtensionStorageSetting(panel: true),
            ),
          ),
      ],
    );
  }

  /// The last two parts of a path, enough to tell where it is.
  String _pathOf(String? folder) {
    if (folder == null) return l10n.setupNoFolderPicked;
    final separator = folder.contains('\\') ? '\\' : '/';
    final parts = folder
        .split(separator)
        .where((part) => part.isNotEmpty)
        .toList();
    return parts.length < 2
        ? folder
        : parts.sublist(parts.length - 2).join(separator);
  }

  Widget _fieldText(
    String text, {
    required double size,
    required FontWeight weight,
    required Color color,
  }) => FittedBox(
    fit: BoxFit.scaleDown,
    alignment: AlignmentDirectional.centerStart,
    child: ConstrainedBox(
      constraints: BoxConstraints(maxWidth: stage.columnWidth * 1.15),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: stage
            .buttonFont(size)
            .copyWith(fontWeight: weight, color: color, height: 1.3),
      ),
    ),
  );

  @override
  Path entrance(double f) {
    final path = Path();
    final count = _blocks;
    final width = stage.width / count;
    for (var i = 0; i < count; i++) {
      final delay =
          (count - 1 - i) / count * .3 + const [0, .04, .015, .055, .02][i % 5];
      final height =
          (stage.height + 60) * smooth(segment(f, delay, .62 + delay));
      if (height <= 0) continue;
      path.addRRect(
        RRect.fromRectAndCorners(
          Rect.fromLTWH(
            i * width - .6,
            stage.height - height,
            width + 1.2,
            height + 40,
          ),
          topLeft: Radius.circular(width * .46),
          topRight: Radius.circular(width * .46),
        ),
      );
    }
    return path;
  }
}

/// What the big folder holds at the moment.
class _Shown {
  _Shown(this.folder, this.name, this.covers, {this.isSample = false});

  final String? folder;
  final String name;
  final int covers;
  final bool isSample;
  int songs = 0;
}

/// A folder in the hand or on its way into the big one.
class _Carried {
  _Carried(this.name, this.at, {this.folders});

  final String name;

  /// On the stage, where it was let go.
  Offset at;

  /// Null for the one the step shows by itself.
  final List<String>? folders;
  double size = 0;
  double? goesAt;

  void letGo(double now) => goesAt = now;
}
