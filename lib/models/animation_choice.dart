/// Who decides which animations play: the device's budget or the listener.
enum AnimationChoice { automatic, all, custom }

/// A part of the app whose animations [AnimationChoice.custom] turns on or
/// off. The names are saved in the settings.
enum MotionArea {
  pages,
  player,
  lyrics,
  pictures,

  /// Buttons, rows, numbers and whatever no other area claims.
  details;

  /// The areas with motion that the Mornye style also saves on slow devices.
  static const mornye = [player, lyrics, pictures];
}

/// Unknown names come from a newer version and are left out.
Set<MotionArea> motionAreasFromJson(Object? value) => {
  if (value is List)
    for (final name in value) ?MotionArea.values.asNameMap()[name],
};

List<String> motionAreasToJson(Set<MotionArea> areas) => [
  for (final area in areas) area.name,
];
