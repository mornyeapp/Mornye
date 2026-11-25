import 'package:material_ui/material_ui.dart';

/// Audiobooks: the books found in the listener's audiobook folders.
class AudiobooksView extends StatelessWidget {
  const AudiobooksView({super.key, this.showHeader = true});

  /// False inside the Material Library pager, which has its own header.
  final bool showHeader;

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
