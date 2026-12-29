import 'package:material_ui/material_ui.dart';
import 'package:mornye/screens/settings/places/place_parts.dart';
import 'package:mornye/screens/settings/places/settings_place.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/adaptive_layout.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:mornye/widgets/settings_part_scope.dart';

/// One part of Settings on a page of its own, laid out as its place does it
/// in the refreshed Material look.
class SettingsPartPage extends StatelessWidget {
  const SettingsPartPage(this.part, {super.key, this.target});

  final SettingsPart part;

  /// The row a search leads to, by its label.
  final String? target;

  @override
  Widget build(BuildContext context) {
    final list = CustomScrollView(
      slivers: [
        SettingsPartScope(
          child: MornyeSettingsTheme(
            child: PageColumn(active: true, child: settingsPartSliver(part)),
          ),
        ),
      ],
    );
    return Scaffold(
      body: target == null
          ? list
          : SettingsSearchHighlightScope(targetLabel: target!, child: list),
    );
  }
}
