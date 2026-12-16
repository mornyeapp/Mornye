import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/radio/radio_view.dart';

/// Live radio as a page of its own.
class RadioScreen extends StatelessWidget {
  const RadioScreen({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(body: RadioView());
}
