import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:html/dom.dart' as dom;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/services/media_chapters.dart';
import 'package:mornye/services/podcasts/podcast_chapters.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/utils/editorial_notes.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/podcasts/podcast_common.dart';
import 'package:mornye/widgets/settings_group.dart';
import 'package:url_launcher/url_launcher.dart';

/// The chapters of an episode: its chapters file, else its inline ones.
final podcastEpisodeChaptersProvider = FutureProvider.autoDispose
    .family<List<MediaChapter>, PodcastEpisode>(
      (ref, episode) =>
          loadPodcastChapters(episode, fetch: ref.watch(podcastFetchProvider)),
    );

/// Opens the details of [view]: its facts, chapters and show notes. A
/// centered dialog on desktop, as every app sheet is.
Future<void> showPodcastEpisodeDetails(
  BuildContext context,
  PodcastEpisodeView view,
) => showAppScrollableBottomSheet<void>(
  context: context,
  title: view.episode.title,
  subtitle: view.show.title,
  builder: (sheetContext, controller) =>
      PodcastEpisodeDetails(view: view, controller: controller),
);

/// The body of the episode details sheet.
class PodcastEpisodeDetails extends ConsumerWidget {
  const PodcastEpisodeDetails({super.key, required this.view, this.controller});

  final PodcastEpisodeView view;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final tokens = context.tokens;
    final episode = view.episode;
    final chapters = ref.watch(podcastEpisodeChaptersProvider(episode));
    final size = episode.sizeBytes;
    final facts = [
      if (episode.published case final date?)
        SettingsItem(
          title: l10n.podcastPublished,
          trailing: Text(podcastDateLabel(context, date)),
        ),
      if (episode.duration case final length? when length > Duration.zero)
        SettingsItem(
          title: l10n.podcastLength,
          trailing: Text(podcastLengthLabel(context, length)),
        ),
      if (size != null && size > 0)
        SettingsItem(
          title: l10n.podcastSize,
          trailing: Text(formatBytes(size)),
        ),
    ];
    final list = chapters.value ?? const <MediaChapter>[];
    return ListView(
      controller: controller,
      padding: EdgeInsets.only(bottom: tokens.gapXl),
      children: [
        if (facts.isNotEmpty) SettingsGroup(children: facts),
        if (chapters.isLoading && !chapters.hasValue)
          Padding(
            padding: EdgeInsets.symmetric(horizontal: tokens.gapLg),
            child: ShimmerLoading(
              child: Column(
                children: [
                  for (var i = 0; i < 3; i++)
                    Padding(
                      padding: EdgeInsets.symmetric(vertical: tokens.gapSm),
                      child: const SkeletonBox(
                        width: double.infinity,
                        height: 40,
                      ),
                    ),
                ],
              ),
            ),
          )
        else if (list.isNotEmpty) ...[
          SettingsSectionHeader(title: l10n.podcastChapters),
          SettingsGroup(
            children: [
              for (final chapter in list)
                Semantics(
                  hint: l10n.podcastPlayFromChapter(chapter.title),
                  child: SettingsItem(
                    title: chapter.title,
                    trailing: Text(podcastClockLabel(chapter.start)),
                    onTap: () {
                      Navigator.of(context).maybePop();
                      ignorePodcastFuture(
                        ref
                            .read(podcastEpisodePlayerProvider)
                            .playFrom(view, chapter.start),
                      );
                    },
                  ),
                ),
            ],
          ),
        ],
        if (episode.description.trim().isNotEmpty) ...[
          SettingsSectionHeader(title: l10n.podcastShowNotes),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: tokens.gapLg + 4),
            child: PodcastNotesText(notes: episode.description),
          ),
        ],
      ],
    );
  }
}

/// A position as "1:02:03" or "2:03".
String podcastClockLabel(Duration position) {
  final hours = position.inHours;
  final minutes = position.inMinutes % 60;
  final seconds = (position.inSeconds % 60).toString().padLeft(2, '0');
  if (hours == 0) return '$minutes:$seconds';
  return '$hours:${minutes.toString().padLeft(2, '0')}:$seconds';
}

/// Show notes as readable text: HTML through the editorial sanitizer, with
/// paragraphs, lists, emphasis and links a tap opens in the browser. Bare
/// web addresses in the text open too.
class PodcastNotesText extends StatefulWidget {
  const PodcastNotesText({super.key, required this.notes});

  final String notes;

  @override
  State<PodcastNotesText> createState() => _PodcastNotesTextState();
}

class _PodcastNotesTextState extends State<PodcastNotesText> {
  static final _space = RegExp(r'[\t\f\v ]+');
  static final _bareLink = RegExp(r'https?://[^\s<>"]+[^\s<>".,;:!?)\]]');

  final _recognizers = <TapGestureRecognizer>[];
  String? _source;
  Color? _linkColor;
  TextSpan _span = const TextSpan();

  @override
  void dispose() {
    _disposeRecognizers();
    super.dispose();
  }

  void _disposeRecognizers() {
    for (final recognizer in _recognizers) {
      recognizer.dispose();
    }
    _recognizers.clear();
  }

  TapGestureRecognizer _open(String link) {
    final recognizer = TapGestureRecognizer()
      ..onTap = () {
        final uri = Uri.tryParse(link);
        if (uri == null ||
            !const {'http', 'https', 'mailto'}.contains(uri.scheme)) {
          return;
        }
        launchUrl(uri, mode: LaunchMode.externalApplication);
      };
    _recognizers.add(recognizer);
    return recognizer;
  }

  List<InlineSpan> _text(String text, Color link) {
    final spans = <InlineSpan>[];
    var at = 0;
    for (final match in _bareLink.allMatches(text)) {
      if (match.start > at) {
        spans.add(TextSpan(text: text.substring(at, match.start)));
      }
      final url = match.group(0)!;
      spans.add(
        TextSpan(
          text: url,
          style: TextStyle(color: link, decoration: TextDecoration.underline),
          recognizer: _open(url),
        ),
      );
      at = match.end;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return spans;
  }

  void _build(Color link) {
    if (_source == widget.notes && _linkColor == link) return;
    _source = widget.notes;
    _linkColor = link;
    _disposeRecognizers();
    final fragment = parseEditorialNotes(widget.notes);
    final formatted = fragment.children.isNotEmpty;
    List<InlineSpan> spans(List<dom.Node> nodes, {String? href}) => [
      for (final node in nodes)
        if (node is dom.Text)
          if (href != null)
            TextSpan(
              text: node.data.replaceAll(_space, ' '),
              style: TextStyle(
                color: link,
                decoration: TextDecoration.underline,
              ),
              recognizer: _open(href),
            )
          else
            ..._text(
              formatted ? node.data.replaceAll(_space, ' ') : node.data,
              link,
            )
        else if (node is dom.Element)
          if (node.localName == 'br')
            const TextSpan(text: '\n')
          else ...[
            if (node.localName == 'li') const TextSpan(text: '• '),
            TextSpan(
              style: switch (node.localName) {
                'b' || 'strong' => const TextStyle(fontWeight: FontWeight.bold),
                'i' || 'em' => const TextStyle(fontStyle: FontStyle.italic),
                _ => null,
              },
              children: spans(
                node.nodes,
                href: node.localName == 'a'
                    ? node.attributes['href'] ?? href
                    : href,
              ),
            ),
            if (const {'p', 'div', 'ul', 'ol'}.contains(node.localName))
              const TextSpan(text: '\n\n')
            else if (node.localName == 'li')
              const TextSpan(text: '\n'),
          ],
    ];
    final top = spans(fragment.nodes);
    // Paragraph breaks at the end are not part of the notes.
    bool blank(InlineSpan span) =>
        span is TextSpan &&
        span.children == null &&
        (span.text ?? '').trim().isEmpty;
    while (top.isNotEmpty && blank(top.last)) {
      top.removeLast();
    }
    _span = TextSpan(children: top);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    _build(theme.colorScheme.primary);
    final text = _span.toPlainText().trimRight();
    if (text.isEmpty) return const SizedBox.shrink();
    return SelectionArea(
      child: Text.rich(
        _span,
        style: theme.textTheme.bodyLarge?.copyWith(
          height: 1.45,
          color: theme.colorScheme.onSurface,
        ),
      ),
    );
  }
}
