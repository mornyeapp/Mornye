import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/widgets/connected_tabs.dart';

/// The parts of an open place as one connected run.
class PlaceTabs extends StatelessWidget {
  const PlaceTabs({
    super.key,
    required this.parts,
    required this.selected,
    required this.onSelected,
    this.padding = EdgeInsets.zero,
  });

  static const double height = 44;

  final List<SettingsPart> parts;
  final SettingsPart selected;
  final ValueChanged<SettingsPart> onSelected;

  /// The margin the names scroll through.
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => ConnectedTabs(
    tabs: parts,
    selected: selected,
    label: (part) => part.title(context.l10n),
    onSelected: onSelected,
    height: height,
    padding: padding,
  );
}
