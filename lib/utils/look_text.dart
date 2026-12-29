import 'package:flutter/widgets.dart';

/// The system's text size on a player people put together. Its parts have
/// their places, so small text grows by up to half and large text by a fifth.
@immutable
class LookTextScaler extends TextScaler {
  const LookTextScaler(this.system);

  /// The scaler around [context], which may be one of these already.
  factory LookTextScaler.of(BuildContext context) =>
      switch (MediaQuery.textScalerOf(context)) {
        final LookTextScaler scaler => scaler,
        final system => LookTextScaler(system),
      };

  final TextScaler system;

  @override
  double scale(double fontSize) {
    if (fontSize <= 0) return fontSize;
    final most = 1.5 - .3 * ((fontSize - 16) / 24).clamp(0.0, 1.0);
    return fontSize * (system.scale(fontSize) / fontSize).clamp(.85, most);
  }

  /// How much more room small text takes, from 1 on.
  double get letters {
    final share = scale(13) / 13;
    return share > 1 ? share : 1;
  }

  // [scale] asks the system anew, so only this tells an old size from a new.
  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => system.textScaleFactor;

  @override
  bool operator ==(Object other) =>
      other is LookTextScaler && other.system == system;

  @override
  int get hashCode => Object.hash(LookTextScaler, system);
}

/// Gives a player's text the sizes of a [LookTextScaler].
class LookTextScale extends StatelessWidget {
  const LookTextScale({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => MediaQuery(
    data: MediaQuery.of(
      context,
    ).copyWith(textScaler: LookTextScaler.of(context)),
    child: child,
  );
}
