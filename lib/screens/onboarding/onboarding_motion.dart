import 'dart:math' as math;

/// [t] from [a] to [b] as 0 to 1.
double segment(double t, double a, double b) =>
    ((t - a) / (b - a)).clamp(0.0, 1.0);

double smooth(double x) {
  final t = x.clamp(0.0, 1.0);
  return t * t * (3 - 2 * t);
}

double easeOut(double x) => 1 - math.pow(1 - x.clamp(0.0, 1.0), 3).toDouble();

double mix(double a, double b, double t) => a + (b - a) * t;

/// A spring that can be aimed somewhere else at any moment. A step of
/// infinite length puts it at its target, which reduced motion does.
class StageSpring {
  StageSpring(this.value, {this.stiffness = 380, this.damping = .8})
    : target = value;

  double value;
  double target;
  double velocity = 0;
  final double stiffness;

  /// Damping ratio: below 1 the spring passes its target.
  final double damping;

  /// The most it moves in a second.
  double topSpeed = double.infinity;

  bool get isResting => value == target && velocity == 0;

  double step(double seconds) {
    if (isResting || seconds <= 0) return value;
    if (seconds.isInfinite) {
      jump(target);
      return value;
    }
    final count = math.max(1, (seconds / .004).ceil());
    final h = seconds / count;
    for (var i = 0; i < count; i++) {
      velocity +=
          (-stiffness * (value - target) -
              2 * damping * math.sqrt(stiffness) * velocity) *
          h;
      velocity = velocity.clamp(-topSpeed, topSpeed);
      value += velocity * h;
    }
    if ((value - target).abs() < 1e-4 && velocity.abs() < 1e-3) jump(target);
    return value;
  }

  void jump(double to) {
    value = target = to;
    velocity = 0;
  }
}

/// The same spring as a function of time, from 0 at rest toward 1.
double springAt(double t, {double stiffness = 260, double damping = .62}) {
  if (t <= 0) return 0;
  final w = math.sqrt(stiffness);
  final q = w * math.sqrt(1 - damping * damping);
  return 1 -
      math.exp(-damping * w * t) *
          (math.cos(q * t) + damping * w / q * math.sin(q * t));
}
