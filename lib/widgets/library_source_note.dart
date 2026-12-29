import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/library_source_provider.dart';
import 'package:mornye/utils/library_source_options.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/motion/room_switcher.dart';

/// Says which source a Library list or search is narrowed to, and offers
/// every source again. Takes no space while the Library is shown whole.
///
/// For the pages without a Filters button of their own, where nothing else
/// tells a short list from a small Library.
class LibrarySourceNote extends ConsumerWidget {
  const LibrarySourceNote({super.key, this.padding = EdgeInsets.zero});

  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final source = ref.watch(librarySourceProvider);
    // Folds away when every source is chosen, so the list slides up.
    return RoomSwitcher(
      child: source == null ? null : _note(context, ref, source),
    );
  }

  Widget _note(BuildContext context, WidgetRef ref, String source) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final muted = theme.colorScheme.onSurfaceVariant;
    final label =
        librarySourceLabel(watchLibrarySourceOptions(context, ref), source) ??
        l10n.libraryFilterSource;
    return Padding(
      key: const ValueKey('library-source-note'),
      padding: padding,
      child: Row(
        children: [
          AppIcon.adaptive(Icons.filter_list, size: 18, color: muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              l10n.librarySourceShowing(label),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(color: muted),
            ),
          ),
          ExpressiveButton(
            text: true,
            style: TextButton.styleFrom(visualDensity: VisualDensity.compact),
            onPressed: () =>
                ref.read(librarySourceProvider.notifier).choose(null),
            child: Text(l10n.librarySourceShowAll),
          ),
        ],
      ),
    );
  }
}
