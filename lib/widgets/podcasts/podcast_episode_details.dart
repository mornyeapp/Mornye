import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:html/dom.dart' as dom;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/providers/podcast_provider.dart';
import 'package:mornye/services/media_chapters.dart';
import 'package:mornye/services/podcasts/podcast_chapters.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/theme/mornye_theme.dart';
import 'package:mornye/utils/desktop_platform.dart';
import 'package:mornye/utils/editorial_notes.dart';
import 'package:mornye/utils/string_utils.dart';
import 'package:mornye/widgets/animation_utils.dart';
import 'package:mornye/widgets/app_bottom_sheet.dart';
import 'package:mornye/widgets/desktop/desktop_media_row.dart';
import 'package:mornye/widgets/desktop/desktop_page_controls.dart';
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
    if (context.isMornye && isDesktopPlatform) {
      return _desktop(context, ref, chapters, list);
    }
    final loading = chapters.isLoading && !chapters.hasValue;
    Widget chapterRows() => SettingsGroup(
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
    );
    return ListView(
      controller: controller,
      padding: EdgeInsets.only(bottom: tokens.gapXl),
      children: [
        if (facts.isNotEmpty) SettingsGroup(children: facts),
        if (materialRefreshedLayout(context))
          // Loading holds the loaded rows' heading, box and row height, and
          // the chapters dissolve in over it.
          SkeletonCrossfade(
            child: loading
                ? Column(
                    key: const ValueKey('chapters-loading'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SettingsSectionHeader(title: l10n.podcastChapters),
                      const _ChapterRowsSkeleton(),
                    ],
                  )
                : list.isNotEmpty
                ? Column(
                    key: const ValueKey('chapters'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SettingsSectionHeader(title: l10n.podcastChapters),
                      chapterRows(),
                    ],
                  )
                : const SizedBox(
                    key: ValueKey('no-chapters'),
                    width: double.infinity,
                  ),
          )
        else if (loading)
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
          chapterRows(),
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

  /// A Mornye computer's details on the sheet's background: facts as label
  /// and gray value over hairlines, chapters as an album's numbered list,
  /// 15 pt headings and 13 pt notes.
  Widget _desktop(
    BuildContext context,
    WidgetRef ref,
    AsyncValue<List<MediaChapter>> chapters,
    List<MediaChapter> list,
  ) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final episode = view.episode;
    final size = episode.sizeBytes;
    final facts = [
      if (episode.published case final date?)
        (l10n.podcastPublished, podcastDateLabel(context, date)),
      if (episode.duration case final length? when length > Duration.zero)
        (l10n.podcastLength, podcastLengthLabel(context, length)),
      if (size != null && size > 0) (l10n.podcastSize, formatBytes(size)),
    ];
    final body = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 13,
      height: 16 / 13,
      color: scheme.onSurface,
    );
    Widget heading(String title) => Padding(
      padding: const EdgeInsets.fromLTRB(0, 22, 0, 6),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontSize: 15,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface,
          ),
        ),
      ),
    );
    return ListView(
      controller: controller,
      padding: const EdgeInsets.fromLTRB(24, 4, 24, 24),
      children: [
        for (final (index, (label, value)) in facts.indexed) ...[
          SizedBox(
            height: 30,
            child: Row(
              children: [
                Expanded(child: Text(label, style: body)),
                Text(
                  value,
                  style: body?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
          ),
          if (index < facts.length - 1) const DesktopHairline(),
        ],
        if (chapters.isLoading && !chapters.hasValue) ...[
          heading(l10n.podcastChapters),
          ShimmerLoading(
            child: Column(
              children: [
                for (var i = 0; i < 3; i++)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 8),
                    child: SkeletonBox(width: double.infinity, height: 14),
                  ),
              ],
            ),
          ),
        ] else if (list.isNotEmpty) ...[
          heading(l10n.podcastChapters),
          for (final (index, chapter) in list.indexed)
            Semantics(
              hint: l10n.podcastPlayFromChapter(chapter.title),
              child: DesktopMediaRow(
                title: chapter.title,
                minHeight: 34,
                mark: Text(
                  '${index + 1}',
                  style: body?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                figure: Text(podcastClockLabel(chapter.start)),
                rule: index < list.length - 1,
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
        if (episode.description.trim().isNotEmpty) ...[
          heading(l10n.podcastShowNotes),
          PodcastNotesText(notes: episode.description, compact: true),
        ],
      ],
    );
  }
}

/// Three chapter rows waiting for their file, in the loaded rows' box and
/// row height.
class _ChapterRowsSkeleton extends StatelessWidget {
  const _ChapterRowsSkeleton();

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return SettingsGroup(
      children: [
        for (var i = 0; i < 3; i++)
          ShimmerLoading(
            surface: settingsGroupColor(context),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: tokens.rowPaddingH,
                vertical: tokens.rowPaddingV,
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: tokens.rowMinHeight),
                child: Row(
                  children: [
                    // An empty title line sets the loaded row's height.
                    Text('', style: Theme.of(context).textTheme.bodyLarge),
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: SkeletonBox(
                          width: 120 + i * 36,
                          height: 16,
                          borderRadius: 4,
                        ),
                      ),
                    ),
                    const SkeletonBox(width: 40, height: 14, borderRadius: 4),
                  ],
                ),
              ),
            ),
          ),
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
  const PodcastNotesText({
    super.key,
    required this.notes,
    this.compact = false,
  });

  final String notes;

  /// 13 pt body text, as a Mornye computer's.
  final bool compact;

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
          fontSize: widget.compact ? 13 : null,
          height: 1.45,
          color: theme.colorScheme.onSurface,
        ),
      ),
    );
  }
}
