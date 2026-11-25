import 'package:material_ui/material_ui.dart';
import 'package:mornye/widgets/podcasts/podcasts_view.dart';

/// Podcasts as a page of its own.
class PodcastsScreen extends StatelessWidget {
  const PodcastsScreen({super.key});

  @override
  Widget build(BuildContext context) => const Scaffold(body: PodcastsView());
}
