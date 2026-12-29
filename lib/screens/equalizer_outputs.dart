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

/// Whether direct USB plays, which sends the music past the equalizer.
bool _plainUsb(UsbAudioStatus usb) =>
    usb.reason == 'active' && usb.driver == 'usb_direct';

/// Asks for the listener's headphones, or says why none can be matched now.
Future<HeadphoneCorrection?> _askHeadphones(
  BuildContext context,
  WidgetRef ref,
) async {
  final l10n = context.l10n;
  void say(String message) => showAppSnackBar(context, content: Text(message));
  if (_plainUsb(usbAudioStatus.value)) {
    say(l10n.equalizerDirectUsb);
    return null;
  }
  if (ref.read(equalizerProvider).headphonesKey == null) {
    say(l10n.headphonesConnectFirst);
    return null;
  }
  return showHeadphonesSheet(context);
}

/// The headphones evened out now, which opens their choice.
class _HeadphonesRow extends ConsumerWidget {
  const _HeadphonesRow({required this.gap});

  /// The space above it in Mornye, where no header parts the groups.
  final double gap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final correction = ref.watch(
      equalizerProvider.select((state) => state.correction),
    );
    final l10n = context.l10n;
    final mornye = context.isMornye;
    final model = correction?.model ?? l10n.headphonesOnly;
    final row = SettingsGroup(
      children: [
        SettingsItem(
          icon: mornye ? null : Icons.hearing,
          title: 'AutoEq',
          subtitle: mornye ? null : model,
          trailing: mornye
              ? _DetailValue(
                  correction == null || correction.enabled
                      ? correction?.model ?? ''
                      : l10n.audioInfoOff,
                )
              : null,
          showDivider: false,
          onTap: () => _askHeadphones(context, ref),
        ),
      ],
    );
    if (!mornye) return row;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(height: gap),
        row,
        _Footnote(l10n.headphonesTitle),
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
