import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mornye/models/playback_output.dart';
import 'package:mornye/models/settings.dart';
import 'package:mornye/utils/logger.dart';

final _log = AppLogger('UsbOutput');

/// What Android says about USB audio: whether a DAC is attached, its name,
/// and whether this version can pass songs on to it unchanged.
@immutable
class UsbOutput {
  const UsbOutput({
    required this.connected,
    this.name,
    this.directId,
    this.directName,
    this.androidPassesSongs = true,
  });

  factory UsbOutput.fromMap(Map<Object?, Object?> map) => UsbOutput(
    connected: map['connected'] != false,
    name: switch (map['name']) {
      final String name when name.trim().isNotEmpty => name.trim(),
      _ => null,
    },
    directId: map['directId'] as int?,
    directName: map['directName'] as String?,
    androidPassesSongs: map['passesSongs'] != false,
  );

  final bool connected;
  final String? name;

  /// Two USB DACs can share a product name. Refresh the settings whenever
  /// the attachment selected by the direct driver changes.
  final int? directId;
  final String? directName;

  /// Android 14 or later.
  final bool androidPassesSongs;

  @override
  bool operator ==(Object other) =>
      other is UsbOutput &&
      other.connected == connected &&
      other.name == name &&
      other.directId == directId &&
      other.directName == directName &&
      other.androidPassesSongs == androidPassesSongs;

  @override
  int get hashCode =>
      Object.hash(connected, name, directId, directName, androidPassesSongs);
}

/// The USB output now; null where nothing reports one, or not yet.
final usbOutput = ValueNotifier<UsbOutput?>(null);

StreamSubscription<Object?>? _watch;

/// Starts to follow [usbOutput], once for as long as the app runs.
void watchUsbOutput() {
  if (_watch != null || !Platform.isAndroid) return;
  _watch = const EventChannel('com.zarz.mornye/usb_output')
      .receiveBroadcastStream()
      .listen(
        (event) {
          if (event is Map) usbOutput.value = UsbOutput.fromMap(event);
        },
        onError: (Object error) =>
            _log.w('USB output state unavailable: $error'),
      );
}

/// Whether songs leave the app unchanged with these [settings], so what
/// shapes the sound rests. Without a DAC they play the ordinary way; an
/// output that is not known counts as connected.
bool songsLeaveUnchanged(AppSettings settings, UsbOutput? output) =>
    switch (PlaybackOutput.onAndroid(settings)) {
      PlaybackOutput.usbDac ||
      PlaybackOutput.usbDirect => output?.connected != false,
      PlaybackOutput.hiResPlayer => true,
      _ => false,
    };
