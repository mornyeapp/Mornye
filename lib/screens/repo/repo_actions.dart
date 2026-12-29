import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show DateFormat;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/extension_provider.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_snack_bar.dart';

/// The day [date] stands for, in words while it is near.
String extensionDateLabel(BuildContext context, String date) {
  final day = DateTime.tryParse(date)?.toLocal();
  if (day == null) return date.split('T').first;
  final now = DateTime.now();
  // Calendar days, so late yesterday is not today.
  final days = DateTime.utc(
    now.year,
    now.month,
    now.day,
  ).difference(DateTime.utc(day.year, day.month, day.day)).inDays;
  final l10n = context.l10n;
  return switch (days) {
    <= 0 => l10n.dateToday,
    1 => l10n.dateYesterday,
    < 7 => l10n.dateDaysAgo(days),
    < 30 => l10n.dateWeeksAgo(days ~/ 7),
    < 365 => l10n.dateMonthsAgo(days ~/ 30),
    _ => DateFormat.yMMMd(
      Localizations.localeOf(context).toLanguageTag(),
    ).format(day),
  };
}

/// What the pages of extensions do with one, and what they say about it.
mixin RepoActions<T extends ConsumerStatefulWidget> on ConsumerState<T> {
  /// Installs [ext], from the repository at [registryUrl] when one is named.
  Future<bool> installExtension(
    RepoExtension ext, {
    String? registryUrl,
    SnackBarAction? action,
  }) async {
    final success = await ref
        .read(repoProvider.notifier)
        .installExtensionToDefaultPaths(ext.id, registryUrl: registryUrl);
    if (!mounted) return success;
    sayAboutExtension(
      success
          ? context.l10n.snackbarExtensionInstalled(ext.displayName)
          : _failureMessage(
              context.l10n.snackbarFailedToInstallNamed(ext.displayName),
            ),
      action: success ? action : null,
    );
    return success;
  }

  /// Updates [ext]. When [quiet] only a failure is worth a word.
  Future<bool> updateExtension(RepoExtension ext, {bool quiet = false}) async {
    final success = await ref
        .read(repoProvider.notifier)
        .updateExtensionToDefaultPaths(ext.id);
    if (!mounted || quiet && success) return success;
    sayAboutExtension(
      success
          ? context.l10n.snackbarExtensionUpdatedVersion(
              ext.displayName,
              ext.version,
            )
          : _failureMessage(
              context.l10n.snackbarFailedToUpdateNamed(ext.displayName),
            ),
    );
    return success;
  }

  /// Pull to refresh. A failure with the old list still on screen would
  /// otherwise change nothing visible, so it says so.
  Future<void> refreshRepositories() async {
    await ref.read(repoProvider.notifier).refresh(forceRefresh: true);
    final state = ref.read(repoProvider);
    final error = state.error;
    if (!mounted || error == null || state.extensions.isEmpty) return;
    sayAboutExtension(
      context.l10n.storeActionFailedReason(
        context.l10n.storeLoadError,
        context.friendlyError(error),
      ),
    );
  }

  /// Picks another repository that lists [ext]: an installed one moves its
  /// pin (nothing is reinstalled), and [onInstallSource] hears where one
  /// that is not installed comes from.
  Future<void> changeRepository(
    RepoExtension ext, {
    required ValueChanged<String> onInstallSource,
  }) => showAppChoiceSheet<String>(
    context: context,
    title: context.l10n.storeChangeRepoTooltip,
    subtitle: ext.displayName,
    selected: ext.registryUrl,
    choices: [
      for (final source in ext.sources)
        AppChoice(
          source.registryUrl,
          Icons.link,
          source.registryName.isEmpty
              ? source.registryUrl
              : source.registryName,
          subtitle: 'v${source.version}',
        ),
    ],
    onSelected: (url) async {
      if (url == ext.registryUrl) return;
      if (!ext.isInstalled) return onInstallSource(url);
      await ref.read(repoProvider.notifier).changeExtensionSource(ext.id, url);
      if (!mounted) return;
      final name = ext.sourceEntry(url)?.registryName ?? url;
      sayAboutExtension(
        context.l10n.storeRepositoryChanged(ext.displayName, name),
      );
    },
  );

  void sayAboutExtension(String message, {SnackBarAction? action}) =>
      showAppSnackBar(
        context,
        content: Text(message),
        action: action,
        behavior: SnackBarBehavior.floating,
      );

  /// [failed] with the reason the store or the extension system kept.
  String _failureMessage(String failed) {
    final error =
        ref.read(repoProvider).error ?? ref.read(extensionProvider).error;
    if (error == null || error.trim().isEmpty) return failed;
    return context.l10n.storeActionFailedReason(
      failed,
      context.friendlyError(error),
    );
  }
}
