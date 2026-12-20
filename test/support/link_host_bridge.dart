import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:mornye/services/link/features/link_computer_permissions.dart';
import 'package:mornye/services/link/features/link_handoff.dart';
import 'package:mornye/services/link/features/link_phone_session.dart';
import 'package:mornye/services/link/features/link_track_resolver.dart';
import 'package:mornye/services/link/link_client_api.dart';

import 'link_desktop_fakes.dart';
import 'link_fakes.dart';

Object? _wire(Object? value) =>
    value == null ? null : jsonDecode(jsonEncode(value));

/// A phone's [LinkClientApi] wired to the host in memory: its requests reach
/// the host's real ops through [backend] and come back as JSON, and what the
/// host sends this device arrives as pushes.
class LinkHostBridgeClient implements LinkClientApi {
  LinkHostBridgeClient(
    this.backend,
    this.deviceId, {
    List<String>? features,
    this.connectionState = LinkConnectionState.connected,
  }) : server = LinkServerRecord(
         serverId: 'server-1',
         name: 'Studio',
         connectionId: 'conn-1',
         address: 'https://192.0.2.10:47710',
         fingerprint: fakeFingerprint,
         platform: 'macos',
         features: features,
       ) {
    _sent = backend.sends.listen((sent) {
      if (connectionState != LinkConnectionState.connected) return;
      if (sent.deviceId != null && sent.deviceId != deviceId) return;
      _messages.add(
        Map<String, dynamic>.from(
          _wire(sent.message)! as Map<Object?, Object?>,
        ),
      );
    });
  }

  final FakeLinkBackend backend;
  final String deviceId;
  late final StreamSubscription<Object?> _sent;

  @override
  final LinkServerRecord server;

  @override
  LinkConnectionState connectionState;

  final _states = StreamController<LinkConnectionState>.broadcast(sync: true);
  final _messages = StreamController<Map<String, dynamic>>.broadcast(
    sync: true,
  );
  var _requests = 0;

  /// Every request sent, in order: its op and its arguments.
  final asked = <({String op, Map<String, dynamic> args})>[];

  @override
  Stream<LinkConnectionState> get connectionStates => _states.stream;

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  void setConnection(LinkConnectionState next) {
    connectionState = next;
    _states.add(next);
  }

  /// Every message this phone sent the host, in order.
  final told = <Map<String, dynamic>>[];

  @override
  void send(Map<String, dynamic> message) {
    if (connectionState != LinkConnectionState.connected) return;
    final wired = Map<String, dynamic>.from(
      _wire(message)! as Map<Object?, Object?>,
    );
    told.add(wired);
    backend.message(deviceId, wired);
  }

  Future<Object?> _ask(String op, Map<String, dynamic> args) async {
    final requestId = '$deviceId-${_requests++}';
    final sent = Map<String, dynamic>.from(_wire(args)! as Map);
    asked.add((op: op, args: sent));
    final answer = backend.answers.firstWhere(
      (answer) => answer.requestId == requestId,
    );
    backend.request(op, requestId: requestId, deviceId: deviceId, args: sent);
    final reply = await answer;
    if (reply.error case final error?) throw error;
    return _wire(reply.result);
  }

  @override
  Future<Object?> get(String op, [Map<String, String> query = const {}]) =>
      _ask(op, {...query, '_method': 'GET'});

  @override
  Future<Object?> post(String op, Map<String, dynamic> body) =>
      _ask(op, {...body, '_method': 'POST'});

  @override
  Future<void> upload(
    String name,
    File file, {
    void Function(int sent)? onProgress,
    String? purpose,
  }) => throw UnsupportedError('No uploads in this bridge');

  /// Awaits nothing: a cancel's future belongs to the root zone, and
  /// awaiting it stalls a widget test's fake time.
  Future<void> close() async {
    unawaited(_sent.cancel());
    unawaited(_states.close());
    unawaited(_messages.close());
  }
}

/// A phone on the bridge running the real phone session: it announces what
/// it does, reports its player and answers the host's commands.
class LinkBridgedPhone {
  LinkBridgedPhone(
    FakeLinkBackend backend,
    String deviceId, {
    List<String>? hostFeatures,
    List<LinkLocalTrack> tracks = const [],
    bool answers = true,
    LinkComputerAllows? allows,
  }) : client = LinkHostBridgeClient(backend, deviceId, features: hostFeatures),
       player = FakePhonePlayer(),
       lookup = FakeLibraryLookup([...tracks]) {
    final refs = LinkTrackRefCache(lookup: lookup, server: client.server);
    handoff = LinkHandoff(
      client: client,
      player: player,
      refs: refs,
      resolver: LinkTrackResolver(lookup: lookup, server: client.server),
    );
    if (answers) {
      session = LinkPhoneSession(
        client: client,
        player: player,
        refs: refs,
        handoff: handoff,
        openUrl: (_) {},
        allows: allows,
        queueLocked: () => queueLocked,
        debounce: Duration.zero,
      )..start();
    }
  }

  /// The person locked this phone's queue.
  bool queueLocked = false;

  final LinkHostBridgeClient client;
  final FakePhonePlayer player;
  final FakeLibraryLookup lookup;
  late final LinkHandoff handoff;

  /// Null for an older phone that neither announces nor answers.
  LinkPhoneSession? session;

  String get deviceId => client.deviceId;

  Future<void> close() async {
    session?.dispose();
    await client.close();
  }
}
