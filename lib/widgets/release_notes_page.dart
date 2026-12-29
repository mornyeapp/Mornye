import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/services/release_notes.dart';
import 'package:mornye/widgets/connected_tabs.dart';
import 'package:mornye/widgets/eased_size.dart';
import 'package:mornye/widgets/motion/step_swap.dart';
import 'package:mornye/widgets/picture_sheet/picture_sheet.dart';
import 'package:mornye/widgets/scroll_edge_fade.dart';

/// A tab of a [ReleaseNotesPage], with headings when it has more than one
/// section.
typedef ReleaseNotesTab = ({String label, List<ReleaseSection> sections});

/// Every change of a version, or of several, as a page of the update sheet.
class ReleaseNotesPage extends StatefulWidget {
  const ReleaseNotesPage({
    super.key,
    required this.shape,
    required this.title,
    required this.tabs,
    required this.onBack,
    this.first = 0,
    this.action,
  });

  final PictureSheetShape shape;
  final String title;
  final List<ReleaseNotesTab> tabs;

  /// The tab it opens on.
  final int first;
  final VoidCallback onBack;
  final SheetAction? action;

  @override
  State<ReleaseNotesPage> createState() => _ReleaseNotesPageState();
}

class _ReleaseNotesPageState extends State<ReleaseNotesPage> {
  late int _tab = widget.first;
  int _step = 1;

  /// The changes whose whole text shows.
  final _open = <ReleaseChange>{};

  void _select(int tab) {
    if (tab == _tab) return;
    setState(() {
      _step = tab > _tab ? 1 : -1;
      _tab = tab;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tabs = widget.tabs;
    final sides = EdgeInsets.symmetric(horizontal: widget.shape.padding.left);
    final sections = tabs[_tab].sections;
    final entries = <Object>[
      for (final section in sections) ...[
        if (sections.length > 1) ?section.title,
        ...section.changes,
      ],
    ];
    return SheetPage(
      shape: widget.shape,
      title: widget.title,
      onBack: widget.onBack,
      action: widget.action,
      tabs: tabs.length < 2
          ? null
          : ConnectedTabs<int>(
              tabs: [for (var i = 0; i < tabs.length; i++) i],
              selected: _tab,
              label: (tab) => tabs[tab].label,
              onSelected: _select,
              padding: sides,
              color: sheetGroupColor(context),
            ),
      child: StepSwap(
        value: _tab,
        step: _step,
        axis: Axis.horizontal,
        child: ScrollEdgeFade(
          key: ValueKey(_tab),
          fadeContent: true,
          leading: true,
          size: 28,
          child: ListView.builder(
            padding: sides.copyWith(top: 18, bottom: 24),
            itemCount: entries.length,
            itemBuilder: (context, index) => switch (entries[index]) {
              final ReleaseChange change => _Change(
                change: change,
                open: _open.contains(change),
                onTap: () => setState(() {
                  if (!_open.remove(change)) _open.add(change);
                }),
              ),
              final Object title => _Heading('$title', first: index == 0),
            },
          ),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.title, {required this.first});

  final String title;
  final bool first;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(top: first ? 0 : 12, bottom: 14),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            color: theme.colorScheme.primary,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// A change with the start of its text, and the rest under a press.
class _Change extends StatelessWidget {
  const _Change({
    required this.change,
    required this.open,
    required this.onTap,
  });

  final ReleaseChange change;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final lead = change.lead;
    final hasMore = change.hasMore;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          change.title,
          style: theme.textTheme.titleMedium?.copyWith(
            fontSize: 16,
            height: 1.35,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (lead.isNotEmpty) ...[
          const SizedBox(height: 3),
          Text(
            open ? change.text : lead,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontSize: 14.5,
              height: 1.45,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
        if (hasMore && !open)
          Padding(
            padding: const EdgeInsets.only(top: 3),
            child: Text(
              context.l10n.updateMore,
              style: theme.textTheme.labelLarge?.copyWith(
                color: scheme.primary,
              ),
            ),
          ),
      ],
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: EasedSize(
        child: SizedBox(
          width: double.infinity,
          child: hasMore
              ? Semantics(
                  button: true,
                  expanded: open,
                  child: InkWell(
                    onTap: onTap,
                    borderRadius: BorderRadius.circular(8),
                    splashFactory: NoSplash.splashFactory,
                    hoverColor: Colors.transparent,
                    highlightColor: Colors.transparent,
                    child: text,
                  ),
                )
              : text,
        ),
      ),
    );
  }
}
