import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/app_localizations.dart';
import 'package:mornye/screens/onboarding/desk/desk_step.dart';
import 'package:mornye/screens/onboarding/onboarding_motion.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/screens/onboarding/onboarding_stage.dart';
import 'package:mornye/screens/onboarding/onboarding_step.dart';
import 'package:mornye/screens/onboarding/steps/language_step.dart';

/// Every language at once. Choosing one turns three gears that mesh, and
/// the words of the page with them.
class DeskLanguageStep extends LanguageStep with DeskStep {
  DeskLanguageStep(super.host) {
    _picked = _shown = LanguageStep.inUse(host);
  }

  static const _ink = Color(0xFF07302F);
  static const _light = Color(0xFFC9F5F1);
  static const _big = Offset(236, 344);
  static const _bigTeeth = 9;
  static const _pitch = 20.0;
  static const _tooth = 13.0;

  /// Teeth, direction from the big gear in degrees, colour and text size.
  static const _gears = [
    (teeth: 7, at: 50.0, color: Color(0xFF8AD3CE), size: 38.0),
    (teeth: 5, at: 119.0, color: Color(0xFFFFD05C), size: 27.0),
  ];
  static final _bigGear = LanguageStep.gear(_bigTeeth, _pitch, _tooth);
  static final _smallGears = [
    for (final gear in _gears) LanguageStep.gear(gear.teeth, _pitch, _tooth),
  ];

  final _turn = StageSpring(0, stiffness: 90, damping: .75);
  final _labelIn = [
    for (final _ in _gears) StageSpring(1, stiffness: 170, damping: .6),
  ];
  final _labels = List.filled(_gears.length, -1);

  /// The language in use, and the one shown at the moment.
  int _picked = 0;
  int _shown = 0;
  double _shownAt = -9;
  int _walked = -1;
  bool _touched = false;

  static final _languages = LanguageStep.languages;

  AppLocalizations get _words => LanguageStep.wordsOf(_languages[_shown].code);

  @override
  String get title => _words.onboardingLanguageTitle;
  @override
  String get message => _words.onboardingLanguageMessage;
  @override
  String get action => _words.setupNext;

  @override
  double get wordsTime => math.min(time - .04, stage.now - _shownAt);

  int get _columns => wide ? 3 : 5;
  int get _rows => (_languages.length / _columns).ceil();

  @override
  double get controlsHeight => _rows * 50.0 - 4;

  @override
  void enter() {
    _shown = _picked;
    _shownAt = -9;
    _walked = -1;
  }

  @override
  void update() {
    if (!_touched && !stage.still && !stage.isRead && leaving == 0) {
      // A look at three other languages and back, until a click.
      final at = ((time - 1.5) / 1.35).floor();
      if (at >= 0 && at < 4 && at != _walked) {
        _walked = at;
        final way = [1, 3, 11, 0][at];
        _show((_picked + way) % _languages.length);
      }
    }
    _turn.step(stage.frame);
    for (final spring in _labelIn) {
      spring.step(stage.frame);
    }
  }

  void _show(int index) {
    if (index == _shown) return;
    _turn.target += index > _shown ? 1 : -1;
    _shown = index;
    _shownAt = stage.now;
    host.refresh();
  }

  void _pick(int index) {
    _touched = true;
    _show(index);
    if (index == _picked) return;
    _picked = index;
    host.setup?.chooseLocale(_languages[index].code);
  }

  @override
  void leave() => _touched = true;

  @override
  bool move(int x, int y) {
    // From the one in use, not from one the page only shows.
    final next = _picked + x + y * _columns;
    if (y != 0 && (next < 0 || next >= _languages.length)) return true;
    _pick(next % _languages.length);
    return true;
  }

  /// Two greetings for the small gears, never the one in the middle.
  List<int> get _others => [
    for (final i in const [1, 2, 3])
      if (i != _shown && i < _languages.length) i,
  ];

  @override
  void paintShapes(ShapeBrush brush) {
    final drift = stage.still ? 0.0 : stage.now * .05;
    final turn = _turn.value * math.pi * 2 / 9 * 1.5 + drift;
    final others = _others;
    for (final (i, gear) in _gears.indexed) {
      final angle = gear.at * math.pi / 180;
      final distance = (_bigTeeth + gear.teeth) * _pitch + 2;
      final x = _big.dx + distance * math.sin(angle);
      final y = _big.dy - distance * math.cos(angle);
      final come = stage.rise(time, after: .14 + i * .1, stiffness: 150);
      brush.fill(
        gear.color,
        _smallGears[i],
        frame.x(x),
        frame.y(y),
        gear.teeth * _pitch * come * frame.scale,
        angle +
            math.pi -
            math.pi / gear.teeth +
            _bigTeeth * (angle - turn) / gear.teeth,
      );
      if (i >= others.length) continue;
      if (_labels[i] != others[i]) {
        _labels[i] = others[i];
        _labelIn[i]
          ..value = .3
          ..target = 1;
      }
      final size = come * _labelIn[i].value * frame.scale;
      if (size <= .01) continue;
      final painter = stage.text(
        _languages[others[i]].hello,
        size: gear.size,
        color: _ink,
        weight: FontWeight.w700,
      );
      brush.canvas
        ..save()
        ..translate(frame.x(x), frame.y(y))
        ..scale(size);
      painter.paint(
        brush.canvas,
        Offset(-painter.width / 2, -painter.height / 2),
      );
      brush.canvas.restore();
    }
    brush.fill(
      _ink,
      _bigGear,
      frame.x(_big.dx),
      frame.y(_big.dy),
      _bigTeeth *
          _pitch *
          stage.rise(time, after: .02, stiffness: 150) *
          frame.scale,
      turn,
    );
  }

  @override
  void paintScene(ShapeBrush brush) => paintHello(
    brush.canvas,
    _languages[_shown].hello,
    _big,
    since: math.min(time - (stage.still ? 0 : .15), stage.now - _shownAt),
    scale: 1.5,
  );

  @override
  Widget build(BuildContext context) {
    final columns = _columns;
    final width = (stage.columnWidth - 4 * (columns - 1)) / columns;
    return DeskControls(
      step: this,
      places: [
        for (var i = 0; i < _languages.length; i++)
          Rect.fromLTWH(
            i % columns * (width + 4),
            i ~/ columns * 50,
            width,
            46,
          ),
      ],
      children: [
        for (final (i, language) in _languages.indexed)
          DeskButton(
            color: i == _shown ? _ink : const Color(0xFF93D6D2),
            ink: i == _shown ? _light : _ink,
            radius: BorderRadius.circular(23),
            selected: i == _shown,
            onPressed: () => _pick(i),
            child: Center(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    language.name,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: wide ? 16.5 : 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }

  @override
  Path entrance(double f) {
    final path = Path();
    final width = stage.width;
    final height = stage.height;
    final reach = stage.diagonal;
    OnboardingStep.grow(
      path,
      SoftShape.cookie9,
      mix(width + 100, width * .7, f),
      height * .55,
      mix(20, reach * .98, OnboardingStep.rush(f)),
      -f * 1.5,
    );
    OnboardingStep.grow(
      path,
      SoftShape.cookie7,
      width * .74,
      mix(-90, -10, f),
      reach * .5 * OnboardingStep.rush(segment(f, .08, 1)),
      f * 2,
    );
    OnboardingStep.grow(
      path,
      SoftShape.cookie12,
      width * .46,
      height + 70 * (1 - f),
      reach * .5 * OnboardingStep.rush(segment(f, .16, 1)),
      f * 1.8,
    );
    return path;
  }
}
