import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/settings_provider.dart';
import 'package:mornye/providers/song_parts_model_provider.dart';
import 'package:mornye/services/song_parts.dart';
import 'package:mornye/services/song_parts_model.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/eased_size.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/prompt_sheet.dart';
import 'package:mornye/widgets/song_mixer/mixer_picture.dart';
import 'package:mornye/widgets/song_mixer/mixer_scope.dart';

/// Opens [mixer]. Where only the model can take the song apart it is offered
/// first, and the mixer opens once the model is here.
Future<void> openSongMixer(
  BuildContext context,
  WidgetRef ref,
  SongMixerController mixer,
) async {
  final needsModel =
      playbackSongPartsModel.value == null &&
      !ref.read(songPartsBuiltInProvider);
  if (needsModel && !await offerSongPartsModel(context, ref)) return;
  mixer.openFromButton();
}

/// What to tell the person about a download that ended with [error].
String songPartsProblemText(AppLocalizations l10n, Object error) =>
    error is SongPartsTooSlow ? l10n.songPartsSlow : l10n.songPartsFailed;

/// Offers the model that tells every part of a song apart, and answers
/// whether it is here in the end. The download goes on without the sheet.
Future<bool> offerSongPartsModel(BuildContext context, WidgetRef ref) async {
  final l10n = context.l10n;
  final model = ref.read(songPartsModelProvider.notifier);
  await showAppBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    title: ref.read(songPartsBuiltInProvider)
        ? l10n.songPartsAddTitle
        : l10n.songPartsTitle,
    maxHeightFactor: 0.9,
    dialogSize: AppDialogSize.compact,
    builder: (_) => const SongPartsModelPage(),
  );
  if (!context.mounted) return false;
  final state = ref.read(songPartsModelProvider);
  if (state.isHere || !state.isOnItsWay) return state.isHere;
  try {
    return await model.download();
  } catch (error) {
    if (context.mounted) {
      showAppSnackBar(
        context,
        content: Text(songPartsProblemText(context.l10n, error)),
      );
    }
    return false;
  }
}

class SongPartsModelPage extends ConsumerStatefulWidget {
  const SongPartsModelPage({super.key});

  @override
  ConsumerState<SongPartsModelPage> createState() => _SongPartsModelPageState();
}

class _SongPartsModelPageState extends ConsumerState<SongPartsModelPage> {
  Object? _problem;

  Future<void> _download() async {
    setState(() => _problem = null);
    try {
      if (!await ref.read(songPartsModelProvider.notifier).download()) return;
      _close();
    } catch (error) {
      if (mounted) setState(() => _problem = error);
    }
  }

  void _close() {
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.of(context).pop();
    }
  }

  @override
  void initState() {
    super.initState();
    // Opened again while the download goes on.
    if (ref.read(songPartsModelProvider).isOnItsWay) {
      unawaited(Future.microtask(_download));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final tokens = context.tokens;
    final state = ref.watch(songPartsModelProvider);
    final problem = _problem;
    final size = formatBytes(songPartsModelFile.size);
    final received = state.received;
    final text = problem != null
        ? songPartsProblemText(l10n, problem)
        : state.isOnItsWay
        ? l10n.songPartsLoading
        : ref.watch(songPartsBuiltInProvider)
        ? l10n.songPartsAddAbout
        : l10n.songPartsAbout;
    final gap = SizedBox(height: tokens.gapSm);
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        tokens.gapXl,
        tokens.gapSm,
        tokens.gapXl,
        tokens.gapXl,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          MixerPicture(
            split: true,
            upright: ref.watch(
              settingsProvider.select((s) => s.songMixerUpright),
            ),
          ),
          SizedBox(height: tokens.gapXl),
          EasedSize(
            child: Text(
              text,
              key: const ValueKey('song-parts-text'),
              style: theme.textTheme.bodyLarge?.copyWith(
                color: problem != null
                    ? theme.colorScheme.onSurface
                    : theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          SizedBox(height: tokens.gapLg),
          if (state.isOnItsWay) ...[
            PromptProgress(
              value: state.progress,
              label: received != null
                  ? '${formatMegabytes(received)} / $size'
                  : l10n.songPartsChecking,
              semanticsLabel: l10n.songPartsAll,
            ),
            SizedBox(height: tokens.gapLg),
            ExpressiveButton(
              key: const ValueKey('song-parts-hide'),
              tonal: true,
              onPressed: _close,
              child: Text(l10n.songPartsHide),
            ),
            gap,
            ExpressiveButton(
              key: const ValueKey('song-parts-cancel'),
              text: true,
              onPressed: state.checking
                  ? null
                  : ref.read(songPartsModelProvider.notifier).cancel,
              child: Text(l10n.dialogCancel),
            ),
          ] else if (state.fits) ...[
            ExpressiveButton(
              key: const ValueKey('song-parts-download'),
              onPressed: _download,
              icon: const Icon(Icons.download_outlined),
              child: Text(l10n.dialogDownload),
            ),
            gap,
            Text(
              l10n.songPartsPrivate(size),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ] else
            ExpressiveButton(
              tonal: true,
              onPressed: _close,
              child: Text(l10n.dialogClose),
            ),
        ],
      ),
    );
  }
}
