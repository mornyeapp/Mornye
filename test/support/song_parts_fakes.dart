import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:mornye/services/song_parts_model.dart';

/// A store without files, whose download ends when the test says so.
class FakeSongPartsStore extends SongPartsModelStore {
  FakeSongPartsStore({this.path});

  String? path;
  void Function(int received)? progress;
  Completer<void>? arriving;
  int downloads = 0;

  @override
  Future<String?> installed() async => path;

  @override
  Future<void> download(
    http.Client client,
    void Function(int received) progress,
  ) async {
    downloads++;
    this.progress = progress;
    final arriving = this.arriving = Completer<void>();
    if (client is ClosableClient) {
      client.onClose = () {
        if (!arriving.isCompleted) arriving.completeError(StateError('closed'));
      };
    }
    await arriving.future;
    path = '/model';
  }

  @override
  Future<void> remove() async => path = null;
}

class ClosableClient extends http.BaseClient {
  void Function()? onClose;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) =>
      throw UnimplementedError();

  @override
  void close() => onClose?.call();
}

class FakeSongPartsBench extends SongPartsBench {
  FakeSongPartsBench({this.fast = true, this.passing = true});

  bool fast;
  bool passing;
  Completer<void>? trying;

  @override
  Future<bool> fits() async => fast;

  @override
  Future<bool> passes(String model) async {
    await trying?.future;
    return passing;
  }
}
