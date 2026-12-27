import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/settings/desk/desk_device_permissions.dart';
import 'package:mornye/screens/settings/link_desktop_settings_page.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/theme/app_motion.dart';
import 'package:mornye/theme/app_tokens.dart';
import 'package:mornye/widgets/app_icon.dart';
import 'package:mornye/widgets/app_icon_button.dart';
import 'package:mornye/widgets/desktop/context_menu.dart';
import 'package:mornye/widgets/desktop/row_action_reveal.dart';
import 'package:mornye/widgets/link/desk/desk_devices.dart';
import 'package:mornye/widgets/link/link_device_picture.dart';
import 'package:mornye/widgets/settings_group.dart';

/// The width every row keeps for its icon, so that the words of all groups
/// stand in one line.
const double deskRowLead = 34;

/// A row that stays while it is of no use, such as one that needs sharing to
/// be on. It keeps its place and goes quiet.
class DeskQuiet extends StatelessWidget {
  const DeskQuiet({super.key, required this.quiet, required this.child});

  final bool quiet;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fade = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    return AnimatedOpacity(
      opacity: quiet ? .42 : 1,
      duration: fade.duration,
      curve: fade.curve,
      child: child,
    );
  }
}

/// The room of a row: an icon, what it says and what stands at its end.
class _RowRoom extends StatelessWidget {
  const _RowRoom({
    required this.icon,
    this.color,
    required this.child,
    this.trailing,
  });

  final IconData icon;
  final Color? color;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final tokens = context.tokens;
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: tokens.rowPaddingH,
        vertical: tokens.rowPaddingV,
      ),
      child: Row(
        children: [
          SizedBox(
            width: deskRowLead,
            child: Center(
              heightFactor: 1,
              child: AppIcon(
                icon,
                size: 24,
                color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          SizedBox(width: tokens.rowIconGap),
          Expanded(child: child),
          if (trailing case final trailing?) ...[
            const SizedBox(width: 12),
            trailing,
          ],
        ],
      ),
    );
  }
}

/// A note under the row it belongs to.
class DeskNoteRow extends StatelessWidget {
  const DeskNoteRow({
    super.key,
    required this.icon,
    required this.text,
    this.error = false,
    this.action,
  });

  final IconData icon;
  final String text;
  final bool error;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final ink = error ? scheme.onErrorContainer : scheme.onSurfaceVariant;
    return ColoredBox(
      color: error ? scheme.errorContainer : Colors.transparent,
      child: Semantics(
        liveRegion: error,
        child: _RowRoom(
          icon: icon,
          color: ink,
          trailing: action,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 40),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              heightFactor: 1,
              child: Text(
                text,
                style: theme.textTheme.bodyMedium?.copyWith(color: ink),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// A name and what it is set to, the setting being what matters.
class _NamedValue extends StatelessWidget {
  const _NamedValue({required this.label, required this.value});

  final String label;
  final Widget value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 2),
        DefaultTextStyle.merge(style: theme.textTheme.bodyLarge, child: value),
      ],
    );
  }
}

/// A value that a click copies. The end of the row says so on hover and
/// shows that it worked.
class DeskCopyRow extends StatefulWidget {
  const DeskCopyRow({
    super.key,
    required this.icon,
    required this.label,
    required this.copies,
    this.value,
    this.note,
    this.end,
  });

  final IconData icon;
  final String label;

  /// What a click copies, or null while there is nothing to copy.
  final String? copies;

  /// What stands under [label], as the value or as a [note] about it.
  final String? value;
  final String? note;
  final String? end;

  @override
  State<DeskCopyRow> createState() => _DeskCopyRowState();
}

class _DeskCopyRowState extends State<DeskCopyRow> {
  Timer? _shown;
  bool _focused = false;

  bool get _copied => _shown?.isActive ?? false;

  @override
  void dispose() {
    _shown?.cancel();
    super.dispose();
  }

  Future<void> _copy(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() {
      _shown?.cancel();
      _shown = Timer(const Duration(milliseconds: 1600), () {
        if (mounted) setState(() => _shown = null);
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final copies = widget.copies;
    final change = AppMotion.effectsFast(
      context,
      const AppMotionSpec(Duration.zero, Curves.linear),
    );
    final row = _RowRoom(
      icon: widget.icon,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (copies != null)
            RowActionReveal(
              pinned: _copied || _focused,
              child: Semantics(
                liveRegion: true,
                label: _copied ? l10n.songCopied : null,
                child: SizedBox.square(
                  dimension: 24,
                  child: AnimatedSwitcher(
                    duration: change.duration,
                    child: AppIcon(
                      _copied ? Icons.check : Icons.copy,
                      key: ValueKey(_copied),
                      size: 20,
                      color: _copied ? scheme.primary : scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            ),
          if (widget.end case final end?) ...[
            const SizedBox(width: 12),
            Text(
              end,
              textDirection: TextDirection.ltr,
              style: theme.textTheme.bodyLarge?.copyWith(
                letterSpacing: .4,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ],
      ),
      child: switch (widget.value) {
        final value? => _NamedValue(
          label: widget.label,
          value: Text(value, textDirection: TextDirection.ltr),
        ),
        null => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(widget.label, style: theme.textTheme.bodyLarge),
            if (widget.note case final note?) ...[
              const SizedBox(height: 2),
              Text(
                note,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      },
    );
    return SettingsSearchTarget(
      label: widget.label,
      child: RowActionHost(
        child: MergeSemantics(
          child: Semantics(
            button: copies != null,
            hint: copies == null ? null : l10n.linkDesktopCopy(widget.label),
            child: InkWell(
              onTap: copies == null ? null : () => unawaited(_copy(copies)),
              onFocusChange: (on) => setState(() => _focused = on),
              child: row,
            ),
          ),
        ),
      ),
    );
  }
}

/// The name of this computer, edited where it stands: Enter and leaving the
/// field keep it, Escape gives the old one back.
class DeskNameRow extends ConsumerStatefulWidget {
  const DeskNameRow({super.key});

  /// The longest name the protocol announces.
  static const int most = 63;

  @override
  ConsumerState<DeskNameRow> createState() => _DeskNameRowState();
}

class _DeskNameRowState extends ConsumerState<DeskNameRow> {
  final _text = TextEditingController();
  final _field = FocusNode(debugLabel: 'name of this computer');
  final _row = FocusNode(debugLabel: 'row of the name');
  bool _editing = false;
  bool _focused = false;

  @override
  void initState() {
    super.initState();
    _field.addListener(_onFocus);
  }

  @override
  void dispose() {
    _field
      ..removeListener(_onFocus)
      ..dispose();
    _row.dispose();
    _text.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (!_field.hasFocus && _editing) _done(keep: true, back: false);
  }

  void _edit() {
    final name = ref.read(linkDesktopHostProvider).name;
    _text
      ..text = name
      ..selection = TextSelection(baseOffset: 0, extentOffset: name.length);
    setState(() => _editing = true);
    _field.requestFocus();
  }

  void _done({required bool keep, bool back = true}) {
    if (!_editing) return;
    setState(() => _editing = false);
    final name = _text.text.trim();
    if (keep &&
        name.isNotEmpty &&
        name != ref.read(linkDesktopHostProvider).name) {
      unawaited(ref.read(linkDesktopHostProvider.notifier).setName(name));
    }
    if (back) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _row.requestFocus();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final name = ref.watch(linkDesktopHostProvider.select((s) => s.name));
    final style = theme.textTheme.bodyLarge!;
    final value = _editing
        ? Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: (_, event) {
              if (event is! KeyDownEvent ||
                  event.logicalKey != LogicalKeyboardKey.escape) {
                return KeyEventResult.ignored;
              }
              _done(keep: false);
              return KeyEventResult.handled;
            },
            child: TextField(
              key: const ValueKey('desk-name-field'),
              controller: _text,
              focusNode: _field,
              autofocus: true,
              style: style,
              strutStyle: StrutStyle.fromTextStyle(style),
              decoration: const InputDecoration.collapsed(hintText: null),
              inputFormatters: [
                LengthLimitingTextInputFormatter(DeskNameRow.most),
              ],
              onSubmitted: (_) => _done(keep: true),
            ),
          )
        : Text(
            name,
            style: style,
            strutStyle: StrutStyle.fromTextStyle(style),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          );
    final row = _RowRoom(
      icon: Icons.computer,
      trailing: _editing
          ? const SizedBox.square(dimension: 24)
          : RowActionReveal(
              pinned: _focused,
              child: Tooltip(
                message: l10n.linkDesktopRenameComputer,
                child: SizedBox.square(
                  dimension: 24,
                  child: AppIcon(
                    Icons.edit_outlined,
                    size: 20,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
      child: _NamedValue(label: l10n.linkDesktopDeviceName, value: value),
    );
    return SettingsSearchTarget(
      label: l10n.linkDesktopDeviceName,
      child: RowActionHost(
        child: _editing
            ? row
            : MergeSemantics(
                child: Semantics(
                  button: true,
                  child: InkWell(
                    focusNode: _row,
                    onTap: _edit,
                    onFocusChange: (on) => setState(() => _focused = on),
                    child: row,
                  ),
                ),
              ),
      ),
    );
  }
}

/// A paired phone, or another app with a key of its own. A click opens what
/// it may do, the menu holds the rest.
class DeskDeviceRow extends ConsumerWidget {
  const DeskDeviceRow.phone(DeskPhone this.phone, {super.key}) : app = null;
  const DeskDeviceRow.app(LinkPairedDevice this.app, {super.key})
    : phone = null;

  final DeskPhone? phone;
  final LinkPairedDevice? app;

  LinkPairedDevice get _device => phone?.device ?? app!;

  void _open(BuildContext context, WidgetRef ref) {
    if (phone case final phone?) {
      ref.read(deskDevicesProvider).pick(phone.id);
    }
    openDeskPermissions(context, _device);
  }

  void _menu(BuildContext context, WidgetRef ref, Offset at) {
    final l10n = context.l10n;
    final phone = this.phone;
    final state = ref.read(linkDesktopHostProvider);
    final plays =
        phone != null &&
        (state.chosenPhone == phone.id ||
            state.followedPhone == phone.id ||
            state.togetherPhone == phone.id);
    unawaited(
      showContextMenu(
        context,
        position: at,
        groups: [
          [
            if (phone != null &&
                phone.connected &&
                !plays &&
                state.mayPlayOn(phone.id))
              ContextMenuAction(
                icon: Icons.phone_android,
                label: l10n.linkDesktopContinueOnPhone,
                onSelected: () =>
                    unawaited(DeskMusic(context, ref).toPhone(phone)),
              ),
            ContextMenuAction(
              icon: Icons.tune,
              label: l10n.linkDesktopWhatItMayDo,
              onSelected: () => _open(context, ref),
            ),
          ],
          [
            ContextMenuAction(
              icon: Icons.delete_outline,
              label: l10n.linkDesktopRevoke,
              destructive: true,
              onSelected: () =>
                  unawaited(removeDeskDevice(context, ref, _device)),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final phone = this.phone;
    final device = _device;
    return GestureDetector(
      onSecondaryTapUp: (details) =>
          _menu(context, ref, details.globalPosition),
      child: SettingsItem(
        key: ValueKey('link-device-${device.deviceId}'),
        icon: Icons.vpn_key_outlined,
        leading: phone == null
            ? null
            : DeskQuiet(
                quiet: !phone.connected,
                child: LinkDeviceMark(phone.look, size: deskRowLead),
              ),
        title: phone?.name ?? deskDeviceName(device.name, context.l10n),
        subtitle: linkHostDeviceStatus(
          context,
          device,
          connected: phone?.connected,
        ),
        showDivider: false,
        onTap: () => _open(context, ref),
        trailing: Builder(
          builder: (context) => AppIconButton(
            key: ValueKey('link-more-${device.deviceId}'),
            tooltip: MaterialLocalizations.of(context).moreButtonTooltip,
            icon: const AppIcon(Icons.more_vert, size: 22),
            onPressed: () {
              final box = context.findRenderObject()! as RenderBox;
              _menu(
                context,
                ref,
                box.localToGlobal(box.size.center(Offset.zero)),
              );
            },
          ),
        ),
      ),
    );
  }
}
