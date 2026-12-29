import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';

const _digits = [
  LogicalKeyboardKey.digit1,
  LogicalKeyboardKey.digit2,
  LogicalKeyboardKey.digit3,
  LogicalKeyboardKey.digit4,
  LogicalKeyboardKey.digit5,
  LogicalKeyboardKey.digit6,
  LogicalKeyboardKey.digit7,
  LogicalKeyboardKey.digit8,
  LogicalKeyboardKey.digit9,
];

/// The one of [places] a bare 1 to 9 opens, or null for any other key and
/// while somebody types.
SettingsPlace? placeForKey(KeyEvent event, List<SettingsPlace> places) {
  if (event is! KeyDownEvent) return null;
  final keyboard = HardwareKeyboard.instance;
  if (keyboard.isControlPressed ||
      keyboard.isMetaPressed ||
      keyboard.isAltPressed ||
      keyboard.isShiftPressed) {
    return null;
  }
  final focused = FocusManager.instance.primaryFocus?.context;
  if (focused != null &&
      (focused.widget is EditableText ||
          focused.findAncestorWidgetOfExactType<EditableText>() != null)) {
    return null;
  }
  final index = _digits.indexOf(event.logicalKey);
  return index < 0 ? null : places.elementAtOrNull(index);
}
