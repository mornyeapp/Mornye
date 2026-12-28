import 'package:mornye/models/theme_settings.dart';

/// The style of a part of the app outside its own window: its widgets, or the
/// player over the lock screen.
enum OutsideStyle {
  /// The one the app itself is in.
  app,
  material,
  mornye;

  static OutsideStyle parse(Object? name) => values.asNameMap()[name] ?? app;

  /// The style to draw while the app is in [own].
  AppThemeStyle within(AppThemeStyle own) => switch (this) {
    app => own,
    material => AppThemeStyle.material,
    mornye => AppThemeStyle.mornye,
  };
}

/// What the widgets are drawn in: the settled style, and the Mornye accent.
typedef WidgetDress = ({AppThemeStyle style, int accent});

const WidgetDress materialWidgets = (style: AppThemeStyle.material, accent: 0);
