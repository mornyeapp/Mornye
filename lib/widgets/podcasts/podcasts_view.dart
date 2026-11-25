import 'package:material_ui/material_ui.dart';

/// Podcasts: followed shows, new episodes and finding more.
class PodcastsView extends StatelessWidget {
  const PodcastsView({super.key, this.showHeader = true});

  /// False inside the Material Library pager, which has its own header.
  final bool showHeader;

  @override
  Widget build(BuildContext context) => const SizedBox.expand();
}
