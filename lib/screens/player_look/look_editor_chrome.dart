import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/controllers/player_look_editor.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/models/look_clock.dart';
import 'package:mornye/models/player_look.dart';
import 'package:mornye/screens/player_look/look_options.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/widgets/app_alert_dialog.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/app_text_field.dart';
import 'package:mornye/widgets/expressive_button.dart';
import 'package:mornye/widgets/player_look/look_names.dart';

AppMotionSpec _spatial(BuildContext context) => AppMotion.spatial(
  context,
  const AppMotionSpec(Duration(milliseconds: 300), Curves.easeOutCubic),
);

AppMotionSpec _fade(BuildContext context) => AppMotion.effects(
  context,
  const AppMotionSpec(Duration(milliseconds: 180), Curves.easeOut),
);

/// Takes no width while it is not [shown], and grows into it.
class _Shrink extends StatelessWidget {
  const _Shrink({required this.shown, required this.child});

  final bool shown;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final motion = _fade(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(end: shown ? 1 : 0),
      duration: motion.duration,
      curve: motion.curve,
      builder: (context, value, child) {
        final t = value.clamp(0.0, 1.0);
        return t == 0
            ? const SizedBox(height: 48)
            : ClipRect(
                child: Align(
                  widthFactor: t,
                  alignment: Alignment.centerRight,
                  child: Opacity(opacity: t, child: child),
                ),
              );
      },
      child: child,
    );
  }
}

/// The bar over a player that is changed. While its parts are moved on a
/// phone it names the part in hand.
class LookEditorHeader extends StatelessWidget {
  const LookEditorHeader({
    super.key,
    required this.editor,
    required this.arranging,
    required this.onClose,
    required this.onDone,
  });

  final PlayerLookEditor editor;
  final bool arranging;
  final VoidCallback onClose;
  final VoidCallback onDone;

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    return _OnRest(
      editor: editor,
      followSelection: true,
      builder: (context) {
        final selected = editor.selected;
        final title = !arranging
            ? l10n.lookName(editor.look)
            : selected == null
            ? l10n.playerLookMoveParts
            : selected == PlayerLookEditor.background
            ? l10n.playerLookBackground
            : editor.sticker == null
            ? l10n.lookSlotName(selected)
            : editor.sticker!.words != null
            ? l10n.playerLookWords
            : l10n.playerLookPicture;
        final motion = _fade(context);
        return Row(
          children: [
            _Shrink(
              shown: !arranging,
              child: AppIconButton(
                icon: const Icon(Icons.close),
                tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                onPressed: onClose,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: AnimatedSwitcher(
                duration: motion.duration,
                layoutBuilder: (child, previous) => Stack(
                  alignment: AlignmentDirectional.centerStart,
                  children: [...previous, ?child],
                ),
                child: Semantics(
                  key: ValueKey(title),
                  header: true,
                  child: _BarTitle(title),
                ),
              ),
            ),
            AppIconButton(
              icon: const Icon(Icons.undo),
              tooltip: l10n.queueUndo,
              onPressed: editor.canUndo ? editor.undo : null,
            ),
            _Shrink(
              shown: !arranging,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: AppIconButton.filledTonal(
                  icon: const Icon(Icons.casino_outlined),
                  tooltip: l10n.playerLookSurprise,
                  onPressed: editor.surprise,
                ),
              ),
            ),
            const SizedBox(width: 6),
            ExpressiveButton(onPressed: onDone, child: Text(l10n.dialogDone)),
          ],
        );
      },
    );
  }
}

/// A name in the bar: large where it fits, else smaller in up to two lines.
class _BarTitle extends StatelessWidget {
  const _BarTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final large = theme.textTheme.titleLarge!;
    final scaler = MediaQuery.textScalerOf(context);
    return LayoutBuilder(
      builder: (context, room) {
        final painter = TextPainter(
          text: TextSpan(text: title, style: large),
          textDirection: Directionality.of(context),
          textScaler: scaler,
          maxLines: 1,
        )..layout();
        final fits = painter.width <= room.maxWidth;
        painter.dispose();
        return Text(
          title,
          maxLines: fits || scaler.scale(1) > 1.3 ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style: (fits ? large : theme.textTheme.titleMedium!).copyWith(
            height: fits ? null : 1.2,
            color: theme.colorScheme.onSurface,
          ),
        );
      },
    );
  }
}

/// The groups of choices on a phone: one row that scrolls, with the chosen
/// one's ground sliding along.
class _SectionTabs extends StatefulWidget {
  const _SectionTabs({
    required this.sections,
    required this.section,
    required this.onSection,
  });

  final List<LookSection> sections;
  final LookSection section;
  final ValueChanged<LookSection> onSection;

  @override
  State<_SectionTabs> createState() => _SectionTabsState();
}

class _SectionTabsState extends State<_SectionTabs> {
  final _scroll = ScrollController();
  static const _edge = 16.0;
  static const _gap = 4.0;
  List<double> _widths = const [];

  double _left(int index) {
    var x = _edge;
    for (var i = 0; i < index; i++) {
      x += _widths[i] + _gap;
    }
    return x;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(jump: true));
  }

  @override
  void didUpdateWidget(_SectionTabs old) {
    super.didUpdateWidget(old);
    if (old.section == widget.section) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  void _reveal({bool jump = false}) {
    if (!mounted || !_scroll.hasClients) return;
    final position = _scroll.position;
    final index = widget.sections.indexOf(widget.section);
    final to =
        (_left(index) + _widths[index] / 2 - position.viewportDimension / 2)
            .clamp(0.0, position.maxScrollExtent);
    final motion = _spatial(context);
    if (jump || motion.duration == Duration.zero) return _scroll.jumpTo(to);
    _scroll.animateTo(
      to,
      duration: motion.duration,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = theme.textTheme.labelLarge!;
    final scaler = MediaQuery.textScalerOf(context);
    _widths = [
      for (final section in widget.sections)
        () {
          final painter = TextPainter(
            text: TextSpan(text: section.nameIn(l10n), style: style),
            textDirection: Directionality.of(context),
            textScaler: scaler,
            maxLines: 1,
          )..layout();
          final width = painter.width + 31;
          painter.dispose();
          return width.ceilToDouble();
        }(),
    ];
    final motion = _spatial(context);
    final fade = _fade(context);
    final index = widget.sections.indexOf(widget.section);
    return SizedBox(
      height: 56,
      child: SingleChildScrollView(
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: _left(widget.sections.length) - _gap + _edge,
          child: Stack(
            children: [
              AnimatedPositioned(
                duration: motion.duration,
                curve: motion.curve,
                left: _left(index),
                width: _widths[index],
                top: 8,
                height: 40,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: scheme.secondaryContainer,
                    shape: const StadiumBorder(),
                  ),
                ),
              ),
              for (final (i, section) in widget.sections.indexed)
                Positioned(
                  left: _left(i),
                  width: _widths[i],
                  top: 4,
                  bottom: 4,
                  child: Semantics(
                    button: true,
                    selected: section == widget.section,
                    child: InkWell(
                      customBorder: const StadiumBorder(),
                      onTap: () => widget.onSection(section),
                      child: Center(
                        child: AnimatedDefaultTextStyle(
                          duration: fade.duration,
                          style: style.copyWith(
                            color: section == widget.section
                                ? scheme.onSecondaryContainer
                                : scheme.onSurfaceVariant,
                          ),
                          child: Text(section.nameIn(l10n), maxLines: 1),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Rebuild choices once a drag or a slider has come to rest. The header
/// and toolbar also need the chosen part as soon as the finger takes hold.
class _OnRest extends StatefulWidget {
  const _OnRest({
    required this.editor,
    this.live = false,
    this.followSelection = false,
    required this.builder,
  });

  final PlayerLookEditor editor;

  /// Holds the sliders themselves, so it follows them.
  final bool live;
  final bool followSelection;
  final WidgetBuilder builder;

  @override
  State<_OnRest> createState() => _OnRestState();
}

class _OnRestState extends State<_OnRest> {
  PlayerLook? _look;
  String? _selected;
  bool _canUndo = false;

  @override
  void initState() {
    super.initState();
    widget.editor.addListener(_changed);
  }

  @override
  void didUpdateWidget(_OnRest old) {
    super.didUpdateWidget(old);
    if (old.editor == widget.editor) return;
    old.editor.removeListener(_changed);
    widget.editor.addListener(_changed);
  }

  @override
  void dispose() {
    widget.editor.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    final editor = widget.editor;
    final samePart = editor.selected == _selected;
    if (editor.held != null || !editor.resting && !widget.live) {
      if (!widget.followSelection || samePart) return;
    }
    if (samePart && editor.canUndo == _canUndo && editor.look == _look) return;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    _look = widget.editor.look;
    _selected = widget.editor.selected;
    _canUndo = widget.editor.canUndo;
    return widget.builder(context);
  }
}

/// Makes the whole player the ready one again, at the foot of its choices.
class _ResetButton extends StatelessWidget {
  const _ResetButton({required this.editor, required this.host});

  final PlayerLookEditor editor;
  final LookOptionsHost host;

  @override
  Widget build(BuildContext context) => _OnRest(
    editor: editor,
    builder: (context) => SizedBox(
      width: double.infinity,
      child: ExpressiveButton(
        tonal: true,
        onPressed: host.canReset(editor.look) ? host.onReset : null,
        icon: const Icon(Icons.restart_alt, size: 18),
        child: Text(context.l10n.playerLookReset),
      ),
    ),
  );
}

/// The choices on a phone, one group at a time.
class LookOptionsSheet extends StatelessWidget {
  const LookOptionsSheet({
    super.key,
    required this.section,
    required this.editor,
    required this.host,
    required this.app,
    required this.cover,
  });

  final LookSection section;
  final PlayerLookEditor editor;
  final LookOptionsHost host;
  final ColorScheme app;
  final ColorScheme cover;

  @override
  Widget build(BuildContext context) {
    final fade = _fade(context);
    return Material(
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          const SizedBox(height: 8),
          _SectionTabs(
            sections: LookSection.of(editor.look, editor.form),
            section: section,
            onSection: host.onSection,
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: fade.duration,
              switchInCurve: const Interval(.4, 1),
              switchOutCurve: const Interval(.4, 1),
              layoutBuilder: (child, previous) => Stack(
                alignment: Alignment.topCenter,
                children: [...previous, ?child],
              ),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: animation.drive(
                    Tween(begin: const Offset(0, .05), end: Offset.zero),
                  ),
                  child: child,
                ),
              ),
              child: SingleChildScrollView(
                key: ValueKey(section),
                padding: EdgeInsets.fromLTRB(
                  16,
                  8,
                  16,
                  16 + MediaQuery.paddingOf(context).bottom,
                ),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Column(
                      children: [
                        _OnRest(
                          editor: editor,
                          live: section.slides,
                          builder: (context) => LookOptions(
                            section: section,
                            editor: editor,
                            host: host,
                            app: app,
                            cover: cover,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _ResetButton(editor: editor, host: host),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// All the choices beside the player, where there is room for both.
class LookOptionsPane extends StatefulWidget {
  const LookOptionsPane({
    super.key,
    required this.section,
    required this.editor,
    required this.host,
    required this.app,
    required this.cover,
  });

  /// The group for the part in hand, which scrolls into view.
  final LookSection section;
  final PlayerLookEditor editor;
  final LookOptionsHost host;
  final ColorScheme app;
  final ColorScheme cover;

  @override
  State<LookOptionsPane> createState() => _LookOptionsPaneState();
}

class _LookOptionsPaneState extends State<LookOptionsPane> {
  final _scroll = ScrollController();
  final _groups = {
    for (final section in LookSection.values) section: GlobalKey(),
  };

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(jump: true));
  }

  @override
  void didUpdateWidget(LookOptionsPane old) {
    super.didUpdateWidget(old);
    if (old.section == widget.section) return;
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal());
  }

  void _reveal({bool jump = false}) {
    if (!mounted) return;
    final box = _groups[widget.section]!.currentContext?.findRenderObject();
    if (box == null || !_scroll.hasClients) return;
    final viewport = RenderAbstractViewport.of(box);
    final top = viewport.getOffsetToReveal(box, 0).offset;
    final bottom = viewport.getOffsetToReveal(box, 1).offset;
    final now = _scroll.offset;
    if (now <= top && now >= bottom) return;
    final to = (now > top ? top : math.min(bottom, top)).clamp(
      0.0,
      _scroll.position.maxScrollExtent,
    );
    final motion = _spatial(context);
    if (jump || motion.duration == Duration.zero) return _scroll.jumpTo(to);
    _scroll.animateTo(
      to,
      duration: motion.duration,
      curve: Curves.easeOutCubic,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fade = _fade(context);
    final reset = _ResetButton(editor: widget.editor, host: widget.host);
    // A low window needs all its height for the choices.
    final low = MediaQuery.sizeOf(context).height < 560;
    final choices = Scrollbar(
      controller: _scroll,
      child: SingleChildScrollView(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final section in LookSection.of(
              widget.editor.look,
              widget.editor.form,
            ))
              Padding(
                key: _groups[section],
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 0, 4, 10),
                      child: Semantics(
                        header: true,
                        child: AnimatedDefaultTextStyle(
                          duration: fade.duration,
                          style: theme.textTheme.titleMedium!.copyWith(
                            color: section == widget.section
                                ? scheme.primary
                                : scheme.onSurface,
                          ),
                          child: Text(section.nameIn(context.l10n)),
                        ),
                      ),
                    ),
                    _OnRest(
                      editor: widget.editor,
                      live: section.slides,
                      builder: (context) => LookOptions(
                        section: section,
                        editor: widget.editor,
                        host: widget.host,
                        app: widget.app,
                        cover: widget.cover,
                      ),
                    ),
                  ],
                ),
              ),
            if (low)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: reset,
              ),
          ],
        ),
      ),
    );
    return Material(
      color: scheme.surfaceContainerLow,
      borderRadius: BorderRadius.circular(28),
      clipBehavior: Clip.antiAlias,
      child: low
          ? choices
          : Column(
              children: [
                Expanded(child: choices),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
                  child: reset,
                ),
              ],
            ),
    );
  }
}

typedef _Tool = (IconData, String, VoidCallback);

/// What can be done with the part in hand; with none, what can be added.
class LookEditorToolbar extends StatelessWidget {
  const LookEditorToolbar({
    super.key,
    required this.editor,
    required this.host,
    required this.width,
    required this.onStyle,
    required this.onAddPicture,
    required this.onParts,
    required this.onFixed,
  });

  final PlayerLookEditor editor;
  final LookOptionsHost host;

  /// The most room it can take.
  final double width;

  /// Opens the choices for the part; null where they are always there.
  final VoidCallback? onStyle;
  final VoidCallback onAddPicture;
  final VoidCallback onParts;
  final VoidCallback onFixed;

  VoidCallback _free(VoidCallback act) =>
      () => editor.isFixed(editor.selected) ? onFixed() : act();

  List<_Tool> _tools(BuildContext context) {
    final l10n = context.l10n;
    final selected = editor.selected;
    if (selected == null) {
      return [
        (
          Icons.add_photo_alternate_outlined,
          l10n.playerLookPicture,
          onAddPicture,
        ),
        (Icons.title, l10n.playerLookWords, () => host.onWords(edit: false)),
        (Icons.add, l10n.playerLookTabParts, onParts),
      ];
    }
    final sticker = editor.sticker;
    final background = selected == PlayerLookEditor.background;
    final top = !background && editor.isTop;
    return [
      if (onStyle case final onStyle?)
        (Icons.tune, l10n.playerLookStyle, onStyle),
      if (sticker?.words != null)
        (Icons.title, l10n.desktopMenuEdit, () => host.onWords(edit: true)),
      if (selected == LookSlot.title || selected == LookSlot.date)
        (
          switch (editor.itemOf(selected)?.align ?? 0) {
            < .3 => Icons.format_align_left,
            < .8 => Icons.format_align_center,
            _ => Icons.format_align_right,
          },
          l10n.playerLookAlign,
          _free(
            () => editor.align(switch (editor.itemOf(selected)!.align) {
              < .3 => .5,
              < .8 => 1,
              _ => 0,
            }, selected),
          ),
        ),
      if (editor.turns(selected) && !background ||
          selected == LookSlot.clock &&
              editor.look.clock!.face != LookFace.hands ||
          const {
            LookSlot.buttons,
            LookSlot.line,
            LookSlot.parts,
            LookSlot.volume,
          }.contains(selected))
        (Icons.rotate_right, l10n.playerLookTurn, _free(editor.turn)),
      if (!background)
        (
          top ? Icons.flip_to_back : Icons.flip_to_front,
          top ? l10n.playerLookToBack : l10n.playerLookToFront,
          _free(editor.toggleFront),
        ),
      if (sticker != null)
        (Icons.copy, l10n.trackOptionCopy, editor.copySticker),
      if (selected != LookSlot.buttons || editor.look.isLock)
        (Icons.delete_outline, l10n.dialogRemove, editor.removeSelected),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final motion = _spatial(context);
    final fade = _fade(context);
    return _OnRest(
      editor: editor,
      followSelection: true,
      builder: (context) {
        final tools = _tools(context);
        final each = math.min(74.0, (width - 16) / tools.length);
        return AnimatedContainer(
          duration: motion.duration,
          curve: motion.curve,
          width: tools.length * each + 16,
          height: 68,
          decoration: ShapeDecoration(
            color: scheme.surfaceContainerHigh,
            shape: const StadiumBorder(),
          ),
          clipBehavior: Clip.antiAlias,
          child: AnimatedSwitcher(
            duration: fade.duration,
            switchInCurve: const Interval(.4, 1),
            switchOutCurve: const Interval(.4, 1),
            child: OverflowBox(
              key: ValueKey([for (final (_, name, _) in tools) name].join('/')),
              maxWidth: double.infinity,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  for (final (icon, name, onTap) in tools)
                    _ToolButton(
                      width: each,
                      icon: icon,
                      name: name,
                      onTap: onTap,
                    ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ToolButton extends StatelessWidget {
  const _ToolButton({
    required this.width,
    required this.icon,
    required this.name,
    required this.onTap,
  });

  final double width;
  final IconData icon;
  final String name;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      child: SizedBox(
        width: width,
        height: 68,
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            customBorder: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
            ),
            onTap: onTap,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 23, color: scheme.onSurface),
                const SizedBox(height: 3),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.fade,
                  softWrap: false,
                  textScaler: MediaQuery.textScalerOf(
                    context,
                  ).clamp(maxScaleFactor: 1.2),
                  style: Theme.of(context).textTheme.labelMedium!.copyWith(
                    letterSpacing: 0,
                    color: scheme.onSurface,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Asks for a few words, or changes [words]. Null where nothing changes.
Future<String?> askLookWords(BuildContext context, {String? words}) =>
    showAppDialog<String>(
      context: context,
      // A stray tap beside the dialog would drop the typed text.
      barrierDismissible: false,
      builder: (context) => _WordsDialog(words: words),
    );

class _WordsDialog extends StatefulWidget {
  const _WordsDialog({this.words});

  final String? words;

  @override
  State<_WordsDialog> createState() => _WordsDialogState();
}

class _WordsDialogState extends State<_WordsDialog> {
  late final _words = TextEditingController(text: widget.words);

  @override
  void dispose() {
    _words.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final words = _words.text.trim();
    return AppAlertDialog(
      title: Text(
        widget.words == null
            ? l10n.playerLookAddWords
            : l10n.playerLookEditWords,
      ),
      content: AppTextField(
        controller: _words,
        label: l10n.playerLookYourWords,
        autofocus: true,
        maxLines: 3,
        maxLength: LookSticker.mostWords,
        onChanged: (_) => setState(() {}),
      ),
      actions: [
        AppDialogAction(
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.dialogCancel),
        ),
        AppDialogAction(
          filled: true,
          onPressed: words.isEmpty ? null : () => Navigator.pop(context, words),
          child: Text(widget.words == null ? l10n.shelfAdd : l10n.dialogSave),
        ),
      ],
    );
  }
}
