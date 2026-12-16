import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/audiobooks/audiobooks_view.dart';

/// Audiobooks as a page of its own.
class AudiobooksScreen extends StatelessWidget {
  const AudiobooksScreen({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(body: AudiobooksView());
}
