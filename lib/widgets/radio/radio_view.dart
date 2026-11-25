import 'package:material_ui/material_ui.dart';

/// Live radio: saved stations and the station directory.
class RadioView extends StatelessWidget {
  const RadioView({super.key, this.showHeader = true});

  /// False inside the Material Library pager, which has its own header.
  final bool showHeader;

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
