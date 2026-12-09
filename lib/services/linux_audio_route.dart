import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// PulseAudio and PipeWire's Pulse server expose the sink of each app stream.
/// Reading the default sink is insufficient when the song was moved elsewhere.
String? linuxPlaybackSink(
  List<Object?> inputs,
  List<Object?> sinks,
  int processId,
) {
  final active = {
    for (final input in inputs)
      if (input case {
        'sink': final int sink,
        'properties': {'application.process.id': final String id},
      } when id == processId.toString() && input['corked'] != true)
        sink,
  };
  if (active.length != 1) return null;
  for (final entry in sinks) {
    if (entry case {
      'index': final int index,
      'description': final String name,
    } when index == active.single && name.trim().isNotEmpty) {
      return name;
    }
  }
  return null;
}

bool _pactlAvailable = true;

Future<List<Object?>> _list(String kind) async {
  final process = await Process.start('pactl', ['--format=json', 'list', kind]);
  final timeout = Timer(
    const Duration(seconds: 2),
    () => process.kill(ProcessSignal.sigkill),
  );
  try {
    final output = process.stdout.transform(utf8.decoder).join();
    final errors = process.stderr.drain<void>();
    final text = await output;
    await errors;
    if (await process.exitCode != 0) return const [];
    final json = jsonDecode(text);
    return json is List<Object?> ? json : const [];
  } finally {
    timeout.cancel();
  }
}

Future<String?> linuxPlaybackDeviceName() async {
  if (!_pactlAvailable) return null;
  try {
    final inputs = await _list('sink-inputs');
    if (inputs.isEmpty) return null;
    return linuxPlaybackSink(inputs, await _list('sinks'), pid);
  } on ProcessException catch (error) {
    if (error.errorCode == 2) _pactlAvailable = false;
  } on FormatException {
    // Older clients cannot return a JSON listing.
  }
  return null;
}
