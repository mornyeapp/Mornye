import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/repo_provider.dart';
import 'package:mornye/screens/repo/repositories_screen.dart'
    show confirmRemoveRepository, repoAddFailureMessage;
import 'package:mornye/screens/repo/shelf/shelf_parts.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_loading_indicator.dart';
import 'package:mornye/widgets/settings_group.dart';

/// The places extensions come from, in a sheet, or a dialog on a computer.
Future<void> showShelfRepositories(BuildContext context) =>
    showAppBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      title: context.l10n.storeRepositoriesTitle,
      builder: (context) => const _Repositories(),
    );

class _Repositories extends ConsumerWidget {
  const _Repositories();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final urls = ref.watch(repoProvider.select((state) => state.registryUrls));
    final motion = AppMotion.surface(context);
    final list = Padding(
      padding: EdgeInsets.only(bottom: urls.isEmpty ? 0 : 14),
      child: ShelfGroup(
        children: [
          for (final url in urls)
            _Repository(key: ValueKey('repository-$url'), url: url),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // The sheet closes the gap of a removed one. A size cannot take a
          // duration of zero.
          if (motion.duration == Duration.zero)
            list
          else
            AnimatedSize(
              duration: motion.duration,
              curve: motion.curve,
              alignment: Alignment.topCenter,
              child: list,
            ),
          RepositoryField(onAdded: () => Navigator.of(context).pop()),
        ],
      ),
    );
  }
}

/// One repository: a few of its icons, its name and how much it offers.
class _Repository extends ConsumerWidget {
  const _Repository({super.key, required this.url});

  final String url;

  static const _icon = 36.0, _step = 16.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = context.l10n;
    final source = ref.watch(
      repoProvider.select((state) => state.sourceFor(url)),
    );
    final offered = ref.watch(repoProvider.select((state) => state.extensions));
    final icons = [
      for (final extension in offered)
        if (extension.sources.any((source) => source.registryUrl == url) ||
            extension.registryUrl == url)
          extension.id,
    ].take(3).toList();
    final name = source?.name ?? url;
    final failed = source?.hasError ?? false;
    final ground = settingsGroupColor(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(16, 14, 8, 14),
      child: Row(
        children: [
          if (icons.isNotEmpty)
            SizedBox(
              width: _icon + _step * (icons.length - 1) + 4,
              height: _icon + 4,
              child: Stack(
                children: [
                  for (final (index, id) in icons.indexed.toList().reversed)
                    PositionedDirectional(
                      start: index * _step,
                      top: 0,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: ground,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: ShelfIconBox(id, size: _icon),
                        ),
                      ),
                    ),
                ],
              ),
            )
          else
            Icon(Icons.link, color: scheme.onSurfaceVariant),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                if (name != url)
                  Text(
                    url,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                if (source != null)
                  Text(
                    failed
                        ? context.friendlyError(source.error)
                        : l10n.storeExtensionsCount(source.extensionCount),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: failed ? scheme.error : scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          AppIconButton(
            icon: const Icon(Icons.delete_outline),
            color: scheme.onSurfaceVariant,
            tooltip: l10n.storeRemoveRepoTooltip,
            onPressed: () => confirmRemoveRepository(context, ref, url, name),
          ),
        ],
      ),
    );
  }
}

/// Takes the address of a repository and adds it. Says under itself why one
/// could not be added.
class RepositoryField extends ConsumerStatefulWidget {
  const RepositoryField({super.key, this.onAdded});

  final VoidCallback? onAdded;

  @override
  ConsumerState<RepositoryField> createState() => _RepositoryFieldState();
}

class _RepositoryFieldState extends ConsumerState<RepositoryField> {
  final _controller = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (ref.read(repoProvider).isAddingRepository) return;
    final url = _controller.text.trim();
    if (url.isEmpty) {
      setState(() => _error = context.l10n.storeRepoUrlEmpty);
      return;
    }
    setState(() => _error = null);
    final result = await ref.read(repoProvider.notifier).addRegistryUrl(url);
    if (!mounted) return;
    switch (result.status) {
      case RepoAddStatus.added:
        _controller.clear();
        FocusManager.instance.primaryFocus?.unfocus();
        widget.onAdded?.call();
      case RepoAddStatus.duplicate:
        setState(() => _error = context.l10n.storeRepoAlreadyAdded);
      case RepoAddStatus.failed:
        setState(() => _error = repoAddFailureMessage(context, result.error));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final l10n = context.l10n;
    final adding = ref.watch(
      repoProvider.select((state) => state.isAddingRepository),
    );
    final height = isDesktopPlatform ? 50.0 : 58.0;
    const round = BorderRadius.all(Radius.circular(20));
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          spacing: 8,
          children: [
            Expanded(
              child: TextField(
                key: const ValueKey('repository-url-field'),
                controller: _controller,
                enabled: !adding,
                keyboardType: TextInputType.url,
                textInputAction: TextInputAction.done,
                autocorrect: false,
                onChanged: (_) {
                  // The error was about the address as it was.
                  if (_error != null) setState(() => _error = null);
                },
                onSubmitted: (_) => unawaited(_submit()),
                decoration: InputDecoration(
                  hintText: l10n.storeRepoUrlHint,
                  prefixIcon: const Icon(Icons.link),
                  filled: true,
                  fillColor: scheme.surfaceContainerHighest,
                  constraints: BoxConstraints(minHeight: height),
                  border: const OutlineInputBorder(
                    borderRadius: round,
                    borderSide: BorderSide.none,
                  ),
                  enabledBorder: const OutlineInputBorder(
                    borderRadius: round,
                    borderSide: BorderSide.none,
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: round,
                    borderSide: BorderSide(color: scheme.primary, width: 2),
                  ),
                ),
              ),
            ),
            if (adding)
              SizedBox(
                width: 72,
                height: height,
                child: Center(
                  child: AppLoadingIndicator(size: 32, color: scheme.primary),
                ),
              )
            else
              ShelfButton(
                key: const ValueKey('repository-add'),
                label: l10n.shelfAdd,
                large: true,
                height: height,
                onPressed: () => unawaited(_submit()),
              ),
          ],
        ),
        if (_error case final error?)
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 8, 8, 0),
            child: Semantics(
              liveRegion: true,
              child: Text(
                error,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.error,
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// The page before the first repository: where extensions come from, and the
/// field to add one.
class ShelfInvite extends StatelessWidget {
  const ShelfInvite({super.key, this.error});

  /// Why the saved repositories could not be read.
  final String? error;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Align(
      alignment: AlignmentDirectional.topStart,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Semantics(
                header: true,
                child: Text(
                  context.l10n.storeAddRepoButton,
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    letterSpacing: -.6,
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 10, 24, 18),
              child: Text(
                context.l10n.shelfRepoNote,
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
            const RepositoryField(),
            if (error case final error?)
              Padding(
                padding: const EdgeInsets.fromLTRB(8, 12, 8, 0),
                child: Text(
                  context.friendlyError(error),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: scheme.error,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
