import 'package:flutter/foundation.dart';
import 'package:mornye/models/outside_style.dart';

/// How covers are cut in notifications and widgets.
enum OutsideShape {
  shapes,
  rounded,
  circle;

  static OutsideShape? parse(Object? id) {
    for (final shape in values) {
      if (shape.name == id) return shape;
    }
    return null;
  }

  /// Apple's own notifications and widgets are made of rounded squares.
  static OutsideShape get platform => switch (defaultTargetPlatform) {
    TargetPlatform.iOS || TargetPlatform.macOS => rounded,
    _ => shapes,
  };
}

/// What the status bar and the Dynamic Island say of a run of downloads.
enum OutsideCount {
  songs,
  percent,
  off;

  static OutsideCount parse(Object? id) {
    for (final count in values) {
      if (count.name == id) return count;
    }
    return songs;
  }
}

/// How the app looks outside its own window: its notifications, widgets and
/// Live Activities.
@immutable
class OutsideLook {
  const OutsideLook({
    this.shape,
    this.coverColors = true,
    this.count = OutsideCount.songs,
    this.pictures = true,
    this.downloads = true,
    this.library = true,
    this.versions = true,
    this.widgets = OutsideStyle.app,
  });

  factory OutsideLook.fromJson(Map<String, dynamic> json) => OutsideLook(
    shape: OutsideShape.parse(json['shape']),
    coverColors: json['coverColors'] != false,
    count: OutsideCount.parse(json['count']),
    pictures: json['pictures'] != false,
    downloads: json['downloads'] != false,
    library: json['library'] != false,
    versions: json['versions'] != false,
    widgets: OutsideStyle.parse(json['widgets']),
  );

  /// Null follows the platform.
  final OutsideShape? shape;

  /// Progress takes the colors of the covers, else the app's own.
  final bool coverColors;
  final OutsideCount count;

  /// Results show their covers as a picture.
  final bool pictures;

  /// Say when downloads have finished.
  final bool downloads;

  /// Say what a library scan has found.
  final bool library;

  /// Say that a new version is out.
  final bool versions;

  /// The style of the home screen widgets.
  final OutsideStyle widgets;

  OutsideShape get cut => shape ?? OutsideShape.platform;

  OutsideLook copyWith({
    OutsideShape? shape,
    bool? coverColors,
    OutsideCount? count,
    bool? pictures,
    bool? downloads,
    bool? library,
    bool? versions,
    OutsideStyle? widgets,
  }) => OutsideLook(
    shape: shape ?? this.shape,
    coverColors: coverColors ?? this.coverColors,
    count: count ?? this.count,
    pictures: pictures ?? this.pictures,
    downloads: downloads ?? this.downloads,
    library: library ?? this.library,
    versions: versions ?? this.versions,
    widgets: widgets ?? this.widgets,
  );

  Map<String, dynamic> toJson() => {
    if (shape != null) 'shape': shape!.name,
    'coverColors': coverColors,
    'count': count.name,
    'pictures': pictures,
    'downloads': downloads,
    'library': library,
    'versions': versions,
    'widgets': widgets.name,
  };

  /// What the native side draws by, with the shape and the widgets' [dress]
  /// settled.
  Map<String, Object> toNative(WidgetDress dress) => {
    'shape': cut.name,
    'coverColors': coverColors,
    'count': count.name,
    'pictures': pictures,
    'downloads': downloads,
    'style': dress.style.name,
    'accent': dress.accent,
  };

  @override
  bool operator ==(Object other) =>
      other is OutsideLook &&
      other.shape == shape &&
      other.coverColors == coverColors &&
      other.count == count &&
      other.pictures == pictures &&
      other.downloads == downloads &&
      other.library == library &&
      other.versions == versions &&
      other.widgets == widgets;

  @override
  int get hashCode => Object.hash(
    shape,
    coverColors,
    count,
    pictures,
    downloads,
    library,
    versions,
    widgets,
  );
}
