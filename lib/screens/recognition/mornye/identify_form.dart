import 'package:material_ui/material_ui.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';

/// The sizes of Identify Song in the Mornye style.
enum IdentifyForm {
  /// One column on a sheet at a phone's foot.
  sheet(
    art: 196,
    corner: 12,
    bars: 44,
    note: 60,
    button: 48,
    capsule: 50,
    row: 64,
    thumb: 48,
    thumbCorner: 7,
    edge: 20,
  ),

  /// A panel at the microphone, for a tablet and a phone on its side.
  panel(
    width: 400,
    corners: 28,
    art: 120,
    corner: 10,
    bars: 30,
    note: 38,
    button: 44,
    capsule: 44,
    row: 54,
    thumb: 40,
    thumbCorner: 6,
    edge: 18,
  ),

  /// The panel of a computer.
  computer(
    width: 360,
    corners: 14,
    art: 96,
    corner: 7,
    bars: 24,
    note: 30,
    button: 28,
    capsule: 28,
    row: 44,
    thumb: 32,
    thumbCorner: 4,
    edge: 14,
  );

  const IdentifyForm({
    this.width = 0,
    this.corners = 0,
    required this.art,
    required this.corner,
    required this.bars,
    required this.note,
    required this.button,
    required this.capsule,
    required this.row,
    required this.thumb,
    required this.thumbCorner,
    required this.edge,
  });

  /// The panel's width and corners.
  final double width;
  final double corners;

  /// The cover, its corners, and what stands in its place.
  final double art;
  final double corner;
  final double bars;
  final double note;

  /// The round buttons and the capsule beside them.
  final double button;
  final double capsule;

  /// A song of the list and its cover.
  final double row;
  final double thumb;
  final double thumbCorner;

  /// The room at both sides.
  final double edge;

  /// A window too low for the sheet has the panel, whatever the device.
  static IdentifyForm of(BuildContext context) {
    if (isDesktopPlatform) return computer;
    final screen = MediaQuery.sizeOf(context);
    return screen.shortestSide >= 600 || screen.height < 560 ? panel : sheet;
  }

  bool get isSheet => this == sheet;

  /// How far a panel stays from its button and from the end of the window.
  double get under => this == computer ? 9 : 12;
  double get margin => this == computer ? 8 : 16;

  TextStyle _style(
    BuildContext context,
    double size,
    double height,
    FontWeight weight, {
    bool quiet = false,
  }) {
    final theme = Theme.of(context);
    return theme.textTheme.bodyLarge!.copyWith(
      fontSize: size,
      height: height / size,
      fontWeight: weight,
      letterSpacing: size >= 19 ? -.3 : -.1,
      color: quiet
          ? theme.colorScheme.onSurfaceVariant
          : theme.colorScheme.onSurface,
    );
  }

  TextStyle title(BuildContext context) => switch (this) {
    sheet => _style(context, 22, 28, FontWeight.w700),
    panel => _style(context, 19, 25, FontWeight.w700),
    computer => _style(context, 15, 20, FontWeight.w700),
  };

  TextStyle artist(BuildContext context) => switch (this) {
    sheet => _style(context, 18, 24, FontWeight.w400),
    panel => _style(context, 16, 21, FontWeight.w400),
    computer => _style(context, 13, 17, FontWeight.w400),
  };

  TextStyle about(BuildContext context) => switch (this) {
    sheet => _style(context, 14, 19, FontWeight.w400, quiet: true),
    panel => _style(context, 13, 18, FontWeight.w400, quiet: true),
    computer => _style(context, 12, 16, FontWeight.w400, quiet: true),
  };

  TextStyle message(BuildContext context) => switch (this) {
    sheet => _style(context, 16, 21, FontWeight.w400, quiet: true),
    panel => _style(context, 15, 20, FontWeight.w400, quiet: true),
    computer => _style(context, 13, 17, FontWeight.w400, quiet: true),
  };

  /// Where the sound goes, in small type.
  TextStyle small(BuildContext context) => switch (this) {
    sheet => _style(context, 13, 17, FontWeight.w400, quiet: true),
    panel => _style(context, 12, 16, FontWeight.w400, quiet: true),
    computer => _style(context, 11, 14, FontWeight.w400, quiet: true),
  };

  TextStyle action(BuildContext context) => switch (this) {
    sheet => _style(context, 17, 22, FontWeight.w600),
    panel => _style(context, 15, 20, FontWeight.w600),
    computer => _style(context, 13, 17, FontWeight.w600),
  };

  TextStyle song(BuildContext context) => switch (this) {
    sheet => _style(context, 17, 22, FontWeight.w400),
    panel => _style(context, 15, 20, FontWeight.w400),
    computer => _style(context, 13, 17, FontWeight.w400),
  };

  TextStyle songArtist(BuildContext context) => switch (this) {
    sheet => _style(context, 14, 19, FontWeight.w400, quiet: true),
    panel => _style(context, 13, 18, FontWeight.w400, quiet: true),
    computer => _style(context, 12, 15, FontWeight.w400, quiet: true),
  };

  /// The heading of the songs.
  TextStyle heading(BuildContext context) => switch (this) {
    sheet => _style(context, 17, 22, FontWeight.w600),
    panel => _style(context, 15, 20, FontWeight.w600),
    computer => _style(context, 12, 16, FontWeight.w600, quiet: true),
  };

  static BorderSide line(BuildContext context) =>
      BorderSide(color: MornyeTheme.metadataDividerColor(context), width: .5);
}
