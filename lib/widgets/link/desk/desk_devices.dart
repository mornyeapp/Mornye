import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show Bidi;
import 'package:material_ui/material_ui.dart';
import 'package:mornye/l10n/l10n.dart';
import 'package:mornye/screens/link_pairing/link_pairing_step.dart';
import 'package:mornye/screens/onboarding/onboarding_shapes.dart';
import 'package:mornye/services/link/desktop/link_desktop_backend.dart';
import 'package:mornye/services/link/desktop/link_desktop_host.dart';
import 'package:mornye/widgets/app_snack_bar.dart';
import 'package:mornye/widgets/desktop/desktop_link_devices_sheet.dart';
import 'package:mornye/widgets/link/link_actions.dart';

/// How this computer is drawn beside its phones.
final deskComputerLook = LinkDeviceLook.of(isPhone: false);

const _phoneLooks = [
  LinkDeviceLook(SoftShape.cookie9, Color(0xFFFFD158), Color(0xFF3D2B00)),
  LinkDeviceLook(SoftShape.cookie4, Color(0xFFCBB5FF), Color(0xFF2B1459)),
  LinkDeviceLook(SoftShape.puff, Color(0xFF8FE0BD), Color(0xFF07382A)),
];

/// The look of the [index]th phone paired with this computer.
LinkDeviceLook deskPhoneLook(int index) =>
    _phoneLooks[index % _phoneLooks.length];

/// The look of the phone with this id, or the one it gets once it is paired.
LinkDeviceLook deskLookFor(LinkDesktopHostState host, String? deviceId) {
  final phones = _phonesOf(host);
  final at = phones.indexWhere((device) => device.deviceId == deviceId);
  return deskPhoneLook(at < 0 ? phones.length : at);
}

/// A paired phone as the page shows it.
@immutable
class DeskPhone {
  const DeskPhone({
    required this.device,
    required this.name,
    required this.look,
    required this.connected,
  });

  final LinkPairedDevice device;
  final String name;
  final LinkDeviceLook look;
  final bool connected;

  String get id => device.deviceId;
}

/// The first one first, so that each keeps its look as others come.
List<LinkPairedDevice> _phonesOf(LinkDesktopHostState host) {
  final phones = [
    for (final device in host.devices)
      if (!device.isSubsonicApp) device,
  ];
  final order = {for (final (i, device) in phones.indexed) device: i};
  phones.sort((a, b) {
    final paired = a.pairedMs.compareTo(b.pairedMs);
    return paired != 0 ? paired : order[a]!.compareTo(order[b]!);
  });
  return phones;
}

/// The phones paired with this computer.
List<DeskPhone> deskPhones(LinkDesktopHostState host, AppLocalizations l10n) {
  final connected = {for (final client in host.clients) client.deviceId};
  return [
    for (final (i, device) in _phonesOf(host).indexed)
      DeskPhone(
        device: device,
        name: deskDeviceName(device.name, l10n),
        look: deskPhoneLook(i),
        connected: host.running && connected.contains(device.deviceId),
      ),
  ];
}

/// [name] as a device sent it, safe to put into a sentence: one line of
/// visible characters that cannot turn the text around it.
String deskDeviceName(String name, AppLocalizations l10n, {int most = 48}) {
  final plain = name
      .replaceAll(_invisible, '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  if (plain.isEmpty) return l10n.linkDeviceUnnamed;
  final letters = plain.characters;
  final short = letters.length <= most
      ? plain
      : '${letters.take(most - 1).toString().trimRight()}…';
  // Kept to itself, a name read from the right leaves the words around it.
  return Bidi.hasAnyRtl(short) ? '\u2068$short\u2069' : short;
}

/// Control characters and the ones that change the direction of a text.
final _invisible = RegExp(
  '[\u0000-\u0008\u000B-\u001F\u007F-\u009F\u061C\u200B\u200E\u200F'
  '\u202A-\u202E\u2060-\u206F\uFEFF]',
);

/// The phone beside the computer: the one with the music, else [picked], else
/// one that is there.
DeskPhone? deskFrontPhone(
  LinkDesktopHostState host,
  List<DeskPhone> phones,
  String? picked,
) {
  DeskPhone? find(String? id) =>
      phones.where((phone) => phone.id == id).firstOrNull;
  if (phones.isEmpty) return null;
  return find(host.togetherPhone) ??
      find(host.chosenPhone) ??
      find(host.followedPhone) ??
      find(picked) ??
      phones.where((phone) => phone.connected).firstOrNull ??
      phones.reduce(
        (a, b) => b.device.lastSeenMs > a.device.lastSeenMs ? b : a,
      );
}

/// Where a phone is or will be drawn, on the screen.
typedef DeskPhonePlace = ({Offset center, double radius});

/// What the picture of the devices, the rows beside it, the pairing page and
/// the question of a phone tell each other while the page is open.
class DeskDevices extends ChangeNotifier {
  String? _picked;
  String? _arriving;

  /// The phone the person brought beside the computer.
  String? get picked => _picked;

  /// A phone that is still on its way into the picture.
  String? get arriving => _arriving;

  /// Where the picture has the phone with this id, or room for it. Null
  /// while the picture is not on the screen.
  DeskPhonePlace? Function(String deviceId)? placeOf;

  /// Whether nothing of the app covers the picture.
  bool Function()? inSight;

  /// Whether the picture has the phone with this id already.
  bool Function(String deviceId)? isListed;

  /// Where the free place for the first phone is.
  DeskPhonePlace? Function()? freePlace;

  void pick(String? deviceId) {
    if (_picked == deviceId) return;
    _picked = deviceId;
    notifyListeners();
  }

  /// Keeps [deviceId] out of the picture until [arrive].
  void expect(String deviceId) {
    if (_arriving == deviceId) return;
    _arriving = deviceId;
    notifyListeners();
  }

  void arrive() {
    if (_arriving == null || _gone) return;
    _arriving = null;
    notifyListeners();
  }

  /// The page can close under a phone that is on its way.
  bool _gone = false;

  @override
  void dispose() {
    _gone = true;
    super.dispose();
  }
}

/// Only alive while the picture of the devices is.
final deskDevicesProvider = Provider.autoDispose<DeskDevices>((ref) {
  final devices = DeskDevices();
  ref.onDispose(devices.dispose);
  return devices;
});

/// Moves the music between this computer and its phones, as the list of
/// devices over the player does.
class DeskMusic {
  DeskMusic(this.context, this.ref);

  final BuildContext context;
  final WidgetRef ref;

  LinkDesktopHost get _host => ref.read(linkDesktopHostProvider.notifier);

  /// Whether a click on [phone] takes over what another phone plays.
  static bool takesOver(
    LinkDesktopHost host,
    LinkDesktopHostState state,
    DeskPhone phone,
  ) {
    final source = host.movableSource();
    return source != null &&
        phone.connected &&
        phone.id != source &&
        state.phoneStates[phone.id]?.playing != true;
  }

  Future<void> toComputer() async {
    final state = ref.read(linkDesktopHostProvider);
    if (state.togetherPhone != null) {
      return _deliver(() => _host.endTogether(keepHere: true));
    }
    if (state.chosenPhoneAway) return linkDesktopPlayHere(context, ref);
    return _deliver(_host.continueOnComputer);
  }

  Future<void> toPhone(DeskPhone phone) async {
    final state = ref.read(linkDesktopHostProvider);
    if (state.togetherPhone == phone.id) {
      return _deliver(() => _host.endTogether(keepHere: false));
    }
    if (!takesOver(_host, state, phone)) {
      return _deliver(() => _host.choosePhone(phone.id));
    }
    final l10n = context.l10n;
    final source = _host.movableSource();
    try {
      final skipped = await _host.movePlayback(phone.id);
      if (skipped > 0) _say(l10n.linkDeviceMoveSkipped(skipped, phone.name));
    } on Object catch (error) {
      _say(
        linkDeviceMoveErrorText(
              l10n,
              error,
              phone.name,
              source: source == null
                  ? null
                  : deskDeviceName(_host.deviceName(source), l10n),
            ) ??
            l10n.linkDeviceMoveFailed(phone.name),
      );
    }
  }

  Future<void> _deliver(Future<bool> Function() action) async {
    try {
      if (await action()) return;
    } on Object {
      // The music stays where it was.
    }
    if (context.mounted) _say(context.l10n.linkDesktopNotDelivered);
  }

  void _say(String message) {
    if (context.mounted) showAppSnackBar(context, content: Text(message));
  }
}
