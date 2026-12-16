import 'package:mornye/services/lyrics_sidecar.dart';

class EmptyLyricsSidecar extends LyricsSidecarStore {
  const EmptyLyricsSidecar();

  @override
  Future<String?> read(String source) async => null;
}
