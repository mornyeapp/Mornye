import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/settings/link_device_permissions_page.dart';
import 'package:mornye/screens/settings/places/settings_place_aside.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/widgets/link/desk/desk_devices.dart';

/// Opens what [device] may do in place of the options around [context], or
/// as a page of its own where there is no such place.
void openDeskPermissions(BuildContext context, LinkPairedDevice device) {
  final place = SettingsPlaceAside.maybeOf(context);
  if (place == null) {
    unawaited(showLinkDevicePermissions(context, device));
    return;
  }
  final id = device.deviceId;
  place.open(
    SettingsAside(
      key: ValueKey('desk-permissions-$id'),
      back: context.l10n.linkDesktopBackToDevices,
      title: (_) => _WithDevice(
        id,
        builder: (context, device) =>
            Text(deskDeviceName(device?.name ?? '', context.l10n)),
      ),
      slivers: (_) => [
        _WithDevice(
          id,
          onGone: place.close,
          builder: (context, device) => device == null
              ? const SliverToBoxAdapter()
              : _Permissions(device: device, onRemoved: place.close),
        ),
      ],
    ),
  );
}

/// Builds with the paired device called [id] as it is now, or as it was once
/// it is gone.
class _WithDevice extends ConsumerStatefulWidget {
  const _WithDevice(this.id, {required this.builder, this.onGone});

  final String id;
  final Widget Function(BuildContext context, LinkPairedDevice? device) builder;
  final VoidCallback? onGone;

  @override
  ConsumerState<_WithDevice> createState() => _WithDeviceState();
}

class _WithDeviceState extends ConsumerState<_WithDevice> {
  LinkPairedDevice? _last;

  LinkPairedDevice? _find(List<LinkPairedDevice> devices) =>
      devices.where((device) => device.deviceId == widget.id).firstOrNull;

  @override
  Widget build(BuildContext context) {
    final devices = linkDesktopHostProvider.select((s) => s.devices);
    ref.listen(devices, (_, now) {
      if (_find(now) == null) widget.onGone?.call();
    });
    return widget.builder(context, _last = _find(ref.watch(devices)) ?? _last);
  }
}

class _Permissions extends ConsumerWidget {
  const _Permissions({required this.device, required this.onRemoved});

  final LinkPairedDevice device;
  final VoidCallback onRemoved;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = context.l10n;
    final theme = Theme.of(context);
    final name = deskDeviceName(device.name, l10n);
    return SliverMainAxisGroup(
      slivers: [
        SliverToBoxAdapter(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 552),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 32),
                child: Text(
                  [
                    l10n.linkPermissionsIntro(name),
                    if (device.isSubsonicApp) l10n.linkPermissionsSubsonicOnly,
                  ].join(' '),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
        ...linkDevicePermissionSlivers(
          context,
          device,
          onRemove: () => unawaited(_remove(context, ref, name)),
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 8)),
      ],
    );
  }

  Future<void> _remove(BuildContext context, WidgetRef ref, String name) async {
    if (await linkHostRevoke(context, ref, device, name: name)) onRemoved();
  }
}

/// Removes [device] after asking.
Future<void> removeDeskDevice(
  BuildContext context,
  WidgetRef ref,
  LinkPairedDevice device,
) => linkHostRevoke(
  context,
  ref,
  device,
  name: deskDeviceName(device.name, context.l10n),
);
