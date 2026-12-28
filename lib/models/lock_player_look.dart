import 'package:flutter/foundation.dart';
import 'package:mornye/models/outside_style.dart';
import 'package:mornye/utils/android_tv.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// Whether the player can come over the lock screen here, or show while a
/// computer is left alone. An iPhone lets no app on its lock screen.
bool get hasLockPlayer =>
    isDesktopPlatform ||
    defaultTargetPlatform == TargetPlatform.android && !isAndroidTv;

/// The looks of the lock screen player.
enum LockPlayerStyle {
  /// The time, large, with the cover seen through it.
  clock,

  /// The whole cover, with the song running along its edge.
  cover,

  /// The line being sung, large.
  lyrics;

  static LockPlayerStyle parse(Object? name) =>
      values.asNameMap()[name] ?? clock;
}

/// What the person set for the lock screen player, and on a computer for the
/// page that shows when it is left alone.
@immutable
class LockPlayerLook {
  const LockPlayerLook({
    this.enabled = false,
    this.style = LockPlayerStyle.clock,
    this.whilePaused = false,
    this.movingCovers = true,
    this.swipeSkips = true,
    this.idleMinutes = 3,
    this.design = OutsideStyle.app,
  });

  factory LockPlayerLook.fromJson(Map<String, dynamic> json) {
    const usual = LockPlayerLook();
    bool flag(String key, bool or) => switch (json[key]) {
      final bool value => value,
      _ => or,
    };
    final minutes = json['idleMinutes'];
    return LockPlayerLook(
      enabled: flag('enabled', usual.enabled),
      style: LockPlayerStyle.parse(json['style']),
      whilePaused: flag('whilePaused', usual.whilePaused),
      movingCovers: flag('movingCovers', usual.movingCovers),
      swipeSkips: flag('swipeSkips', usual.swipeSkips),
      idleMinutes: minutes is int && idleChoices.contains(minutes)
          ? minutes
          : usual.idleMinutes,
      design: OutsideStyle.parse(json['design']),
    );
  }

  static const idleChoices = [1, 3, 5, 10];

  final bool enabled;
  final LockPlayerStyle style;

  /// Also shows while the song is paused.
  final bool whilePaused;

  /// Plays the moving cover of a song that has one, in the cover look.
  final bool movingCovers;

  /// A swipe to the side goes to another song.
  final bool swipeSkips;

  /// How long a computer is left alone before the page shows.
  final int idleMinutes;

  /// Which of the app's styles the page is drawn in.
  final OutsideStyle design;

  LockPlayerLook copyWith({
    bool? enabled,
    LockPlayerStyle? style,
    bool? whilePaused,
    bool? movingCovers,
    bool? swipeSkips,
    int? idleMinutes,
    OutsideStyle? design,
  }) => LockPlayerLook(
    enabled: enabled ?? this.enabled,
    style: style ?? this.style,
    whilePaused: whilePaused ?? this.whilePaused,
    movingCovers: movingCovers ?? this.movingCovers,
    swipeSkips: swipeSkips ?? this.swipeSkips,
    idleMinutes: idleMinutes ?? this.idleMinutes,
    design: design ?? this.design,
  );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'style': style.name,
    'whilePaused': whilePaused,
    'movingCovers': movingCovers,
    'swipeSkips': swipeSkips,
    'idleMinutes': idleMinutes,
    'design': design.name,
  };

  @override
  bool operator ==(Object other) =>
      other is LockPlayerLook &&
      other.enabled == enabled &&
      other.style == style &&
      other.whilePaused == whilePaused &&
      other.movingCovers == movingCovers &&
      other.swipeSkips == swipeSkips &&
      other.idleMinutes == idleMinutes &&
      other.design == design;

  @override
  int get hashCode => Object.hash(
    enabled,
    style,
    whilePaused,
    movingCovers,
    swipeSkips,
    idleMinutes,
    design,
  );
}
