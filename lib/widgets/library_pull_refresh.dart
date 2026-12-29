import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/local_library_provider.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/widgets/app_refresh_indicator.dart';
import 'package:mornye/widgets/app_snack_bar.dart';

/// Pulling a page of the Material Library down looks through its folders for
/// new songs and says what it found. Without folders there is nothing to
/// look through, and the page does not pull.
class LibraryPullRefresh extends ConsumerWidget {
  const LibraryPullRefresh({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (context.isMornye) return child;
    final pulls = ref.watch(_hasFolders);
    return AppRefreshIndicator(
      onRefresh: () => checkLibraryFolders(context, ref),
      notificationPredicate: (notification) =>
          pulls && defaultScrollNotificationPredicate(notification),
      child: child,
    );
  }
}

final _hasFolders = Provider.autoDispose<bool>(
  (ref) =>
      ref.watch(settingsProvider.select((s) => s.localLibraryEnabled)) &&
      ref.watch(
        localLibraryProvider.select(
          (s) => s.sources.any((source) => source.enabled && source.available),
        ),
      ),
);

/// How long a pull keeps its indicator. A large folder goes on being read
/// behind it, and the message still comes at the end.
const _longestPull = Duration(seconds: 5);

/// Looks through the Library's folders and says how many songs were new.
Future<void> checkLibraryFolders(BuildContext context, WidgetRef ref) async {
  if (!ref.read(_hasFolders)) return;
  final check = ref.read(localLibraryProvider.notifier).checkForNewSongs().then(
    (added) {
      if (added == null || !context.mounted) return;
      showAppSnackBar(
        context,
        content: Text(
          added == 0
              ? context.l10n.libraryNoNewSongs
              : context.l10n.libraryNewSongs(added),
        ),
      );
    },
  );
  await check.timeout(_longestPull, onTimeout: () {});
}
