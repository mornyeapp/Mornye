part of 'equalizer_screen.dart';

/// Which setting the page changes on a phone: the general one, with a way to
/// give the output playing now its own, or that output's own.
class _OutputScope extends ConsumerWidget {
  const _OutputScope({required this.gap});

  /// The space above it in Mornye, where no header parts the groups.
  final double gap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (output, own) = ref.watch(
      equalizerProvider.select((state) => (state.output, state.own != null)),
    );
    if (isDesktopPlatform || output == null) return const SizedBox.shrink();
    final l10n = context.l10n;
    final name = lyricsOutputLabel(l10n, output);
    final hint = own
        ? l10n.equalizerOutputOnlyHint
        : l10n.equalizerOutputUseHint(name);
    void bind() => ref.read(equalizerProvider.notifier).bindOutput();
    if (!context.isMornye) {
      return SettingsGroup(
        children: [
          SettingsItem(
            icon: lyricsOutputIcon(output.type),
            title: own
                ? l10n.equalizerOutputOnly(name)
                : l10n.equalizerOutputUse(name),
            subtitle: hint,
            showChevron: false,
            onTap: own ? null : bind,
          ),
        ],
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: gap),
        SettingsGroup(
          children: [
            if (own)
              SettingsItem(
                title: l10n.equalizerOutputOnly(name),
                showDivider: false,
              )
            else
              _ActionRow(
                label: l10n.equalizerOutputUse(name),
                onTap: bind,
                last: true,
              ),
          ],
        ),
        _Footnote(hint),
      ],
    );
  }
}

/// The outputs with their own setting, newest first, as the lyrics timing
/// per output is listed.
class _OutputList extends ConsumerWidget {
  const _OutputList();

  static Future<void> _forget(
    BuildContext context,
    WidgetRef ref,
    LyricsOutput output,
  ) async {
    final l10n = context.l10n;
    final remove = await showAppConfirmDialog(
      context,
      title: l10n.equalizerOutputForgetTitle(lyricsOutputLabel(l10n, output)),
      message: l10n.equalizerOutputForgetMessage,
      confirmLabel: l10n.dialogRemove,
      destructive: true,
    );
    if (!remove || !context.mounted) return;
    ref.read(equalizerProvider.notifier).forgetOutput(output.key);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final outputs = ref.watch(
      equalizerProvider.select((state) => state.outputs),
    );
    if (isDesktopPlatform || outputs.isEmpty) return const SizedBox.shrink();
    final presets = ref.watch(
      equalizerProvider.select((state) => state.presets),
    );
    final l10n = context.l10n;
    final entries = outputs.values.toList().reversed.toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SettingsSectionHeader(title: l10n.equalizerOutputs),
        SettingsGroup(
          connected: true,
          children: [
            for (final (index, entry) in entries.indexed)
              SettingsItem(
                key: ValueKey('equalizer-output-${entry.output.key}'),
                icon: lyricsOutputIcon(entry.output.type),
                title: lyricsOutputLabel(l10n, entry.output),
                subtitle: entry.settings.enabled
                    ? _matchingPreset(entry.settings, presets)?.name ??
                          l10n.equalizerCustom
                    : l10n.audioInfoOff,
                trailing: AppIconButton(
                  tooltip: l10n.dialogRemove,
                  onPressed: () => _forget(context, ref, entry.output),
                  icon: const Icon(Icons.close),
                ),
                showDivider: index < entries.length - 1,
              ),
          ],
        ),
      ],
    );
  }
}
