import 'material_first_tap_performance_test.dart' as first_tap;
import 'mixer_motion.dart';

/// Sample first use before exercising continuous gestures in both styles.
void main() {
  first_tap.main();
  measureMixerMotion();
}
