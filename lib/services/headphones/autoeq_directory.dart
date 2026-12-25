import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:mornye/constants/app_info.dart';
import 'package:mornye/models/equalizer_filter_text.dart';
import 'package:mornye/models/headphone_correction.dart';
import 'package:mornye/utils/logger.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

final _log = AppLogger('AutoEq');

/// Why AutoEq could not be read, for the page to word.
enum AutoEqFailure { offline, unavailable }

class AutoEqException implements Exception {
  const AutoEqException(this.failure, [this.detail]);

  final AutoEqFailure failure;
  final String? detail;

  @override
  String toString() =>
      'AutoEqException(${failure.name}${detail == null ? '' : ': $detail'})';
}

/// One measurement of a [HeadphoneModel].
@immutable
class HeadphoneProfile {
  const HeadphoneProfile({
    required this.source,
    required this.path,
    required this.overEar,
  });

  /// Who measured the headphones.
  final String source;

  /// The folder of the profile in AutoEq's results, percent-encoded.
  final String path;
  final bool overEar;
}

/// Headphones AutoEq has a correction for.
@immutable
class HeadphoneModel {
  HeadphoneModel(this.name, this.profiles)
    : plain = plainHeadphoneName(name),
      _short = plainHeadphoneName(_withoutMaker(name)),
      _shortest = plainHeadphoneName(_withoutMaker(name).split('(').first),
      _lower = name.toLowerCase();

  static String _withoutMaker(String name) =>
      name.contains(' ') ? name.substring(name.indexOf(' ')) : name;

  final String name;

  /// One per person or site that measured them, the most trusted first.
  final List<HeadphoneProfile> profiles;

  /// [name] in small letters and digits alone.
  final String plain;

  /// [plain] without the maker, and also without a note in parentheses.
  final String _short, _shortest;
  final String _lower;

  bool get overEar => profiles.first.overEar;
}

final _notPlain = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// [name] in small letters and digits alone, so "WH-1000XM4" and "wh 1000xm4"
/// are the same.
String plainHeadphoneName(String name) =>
    name.toLowerCase().replaceAll(_notPlain, '');

/// Every model AutoEq has, sorted by name.
@immutable
class HeadphoneIndex {
  const HeadphoneIndex(this.models);

  final List<HeadphoneModel> models;

  // The rigs that agree best with a real ear come first.
  static const _trusted = [
    'oratory1990',
    'crinacle on GRAS 43AG-7',
    'Rtings on Bruel & Kjaer 5128',
    'crinacle on Bruel & Kjaer 4620',
    'crinacle on 711',
    'Rtings on HMS II.3',
    'Innerfidelity',
    'Headphone.com Legacy',
    'Super Review',
  ];

  static final _line = RegExp(r'^- \[(.+?)\]\(\./(\S+)\) by (.+)$');

  /// Reads AutoEq's `results/INDEX.md`, a Markdown list with a line for every
  /// measurement.
  factory HeadphoneIndex.parse(String source) {
    final names = <String, String>{};
    final found = <String, List<(int, HeadphoneProfile)>>{};
    for (final line in const LineSplitter().convert(source)) {
      final match = _line.firstMatch(line);
      if (match == null) continue;
      // A few names carry a zero-width space.
      final name = match[1]!.replaceAll('\u200B', '').trim();
      final path = match[2]!, by = match[3]!.trim();
      if (path.contains('..')) continue;
      final rank = _trusted.indexOf(by);
      final key = name.toLowerCase();
      names[key] ??= name;
      (found[key] ??= []).add((
        rank < 0 ? _trusted.length : rank,
        HeadphoneProfile(
          source: by.split(' on ').first,
          path: path,
          overEar: path.contains('over-ear'),
        ),
      ));
    }
    final models = <HeadphoneModel>[];
    for (final MapEntry(:key, value: profiles) in found.entries) {
      // A merge sort keeps the list's own order between equals.
      mergeSort(profiles, compare: (a, b) => a.$1.compareTo(b.$1));
      final sources = <String>{};
      models.add(
        HeadphoneModel(names[key]!, [
          for (final (_, profile) in profiles)
            if (sources.add(profile.source)) profile,
        ]),
      );
    }
    models.sort((a, b) => a._lower.compareTo(b._lower));
    return HeadphoneIndex(List.unmodifiable(models));
  }

  /// The models with every word of [query], those that begin with it first.
  List<HeadphoneModel> search(String query) {
    final words = query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .map(plainHeadphoneName)
        .where((word) => word.isNotEmpty)
        .toList();
    if (words.isEmpty) return models;
    final whole = words.join();
    final first = <HeadphoneModel>[], second = <HeadphoneModel>[];
    final rest = <HeadphoneModel>[];
    for (final model in models) {
      if (!words.every(model.plain.contains)) continue;
      if (model.plain.startsWith(whole)) {
        first.add(model);
      } else if (model.plain.contains(whole)) {
        second.add(model);
      } else {
        rest.add(model);
      }
    }
    return [...first, ...second, ...rest];
  }

  /// The model a device calling itself [deviceName] most likely is. Devices
  /// often leave the maker out ("WH-1000XM4"), and phones put their owner in
  /// front ("Sam's AirPods Pro").
  HeadphoneModel? matching(String deviceName) {
    final device = plainHeadphoneName(deviceName);
    if (device.length < 4 || _anyDevice.contains(device)) return null;
    HeadphoneModel? best;
    var bestScore = 0;
    for (final model in models) {
      if (model.plain == device) return model;
      final short = model._short, shortest = model._shortest;
      final score = short == device
          ? 1000
          : shortest == device
          ? 800
          : model.plain.endsWith(device)
          ? 500
          : short.length >= 6 && device.endsWith(short)
          ? short.length
          : 0;
      if (score > bestScore) {
        best = model;
        bestScore = score;
      }
    }
    return best;
  }

  /// Names a device of any kind may have.
  static const _anyDevice = {
    'audio',
    'bluetooth',
    'buds',
    'earbuds',
    'earphone',
    'earphones',
    'headphone',
    'headphones',
    'headset',
    'stereo',
    'wireless',
  };
}

/// Client of AutoEq, a public collection of headphone corrections by Jaakko
/// Pasanen (MIT License). Only the list of models and the profile of a chosen
/// model are read; nothing about the listener is sent.
class AutoEqDirectory {
  /// The project's own page, which its credits lead to.
  static const siteUrl = 'https://github.com/jaakkopasanen/AutoEq';

  AutoEqDirectory({
    http.Client? client,
    Future<Directory> Function()? directory,
    this.timeout = const Duration(seconds: 20),
    this.freshFor = const Duration(days: 30),
  }) : _client = client ?? http.Client(),
       _directory = directory ?? getApplicationSupportDirectory;

  static final instance = AutoEqDirectory();

  static const _results =
      'https://raw.githubusercontent.com/jaakkopasanen/AutoEq/master/results/';
  static const _maxIndexBytes = 8 * 1024 * 1024;
  static const _maxProfileBytes = 64 * 1024;

  final http.Client _client;
  final Future<Directory> Function() _directory;
  final Duration timeout;

  /// How old the kept list may be before a new one is fetched beside it.
  final Duration freshFor;

  HeadphoneIndex? _index;
  Future<HeadphoneIndex>? _loading;
  final _profiles = <String, HeadphoneCorrection>{};

  /// The list, once [index] has read it.
  HeadphoneIndex? get loaded => _index;

  Future<File> get _file async =>
      File(p.join((await _directory()).path, 'autoeq', 'index.gz'));

  /// Every model, from the copy kept on this device where there is one.
  Future<HeadphoneIndex> index() async {
    if (_index case final index?) return index;
    try {
      return _index = await (_loading ??= _loadIndex());
    } finally {
      _loading = null;
    }
  }

  /// The list if this device keeps a copy, without asking the network for one.
  Future<HeadphoneIndex?> kept() async =>
      _index ??= await _readKept(renews: false);

  Future<HeadphoneIndex> _loadIndex() async {
    if (await _readKept(renews: true) case final kept?) return kept;
    return _fetchIndex();
  }

  Future<HeadphoneIndex?> _readKept({required bool renews}) async {
    try {
      final file = await _file;
      if (!await file.exists()) return null;
      final age = DateTime.now().difference(await file.lastModified());
      final index = await compute(_unpack, await file.readAsBytes());
      if (index.models.isEmpty) return null;
      if (renews && (age > freshFor || age.isNegative)) unawaited(_renew());
      return index;
    } catch (error) {
      _log.w('Ignoring the kept list: ${error.runtimeType}');
      return null;
    }
  }

  Future<void> _renew() async {
    try {
      _index = await _fetchIndex();
    } on AutoEqException catch (error) {
      _log.i('Keeping the older list: ${error.failure.name}');
    }
  }

  static HeadphoneIndex _unpack(List<int> bytes) =>
      HeadphoneIndex.parse(utf8.decode(gzip.decode(bytes)));

  static HeadphoneIndex _parse(List<int> bytes) =>
      HeadphoneIndex.parse(utf8.decode(bytes));

  Future<HeadphoneIndex> _fetchIndex() async {
    final bytes = await _get('INDEX.md', _maxIndexBytes);
    final HeadphoneIndex index;
    try {
      index = await compute(_parse, bytes);
    } on FormatException catch (error) {
      throw AutoEqException(AutoEqFailure.unavailable, error.message);
    }
    if (index.models.isEmpty) {
      throw const AutoEqException(AutoEqFailure.unavailable, 'Empty list');
    }
    try {
      final file = await _file;
      await file.parent.create(recursive: true);
      final part = File('${file.path}.part');
      await part.writeAsBytes(gzip.encode(bytes), flush: true);
      await part.rename(file.path);
    } on FileSystemException catch (error) {
      _log.w('Cannot keep the list: ${error.runtimeType}');
    }
    return index;
  }

  /// The correction [profile] holds for [model].
  Future<HeadphoneCorrection> correction(
    HeadphoneModel model,
    HeadphoneProfile profile,
  ) async {
    if (_profiles[profile.path] case final known?) return known;
    final folder = Uri.decodeComponent(profile.path.split('/').last);
    final file = Uri.encodeComponent('$folder ParametricEQ.txt');
    final bytes = await _get('${profile.path}/$file', _maxProfileBytes);
    try {
      final text = EqualizerFilterText.parse(utf8.decode(bytes));
      return _profiles[profile.path] = HeadphoneCorrection(
        model: model.name,
        path: profile.path,
        source: profile.source,
        overEar: profile.overEar,
        filters: List.unmodifiable(
          text.filters
              .where((filter) => filter.enabled && filter.gain != 0)
              .take(HeadphoneCorrection.maxFilters),
        ),
      );
    } on FormatException catch (error) {
      throw AutoEqException(AutoEqFailure.unavailable, error.message);
    }
  }

  Future<List<int>> _get(String path, int maxBytes) async {
    final http.Response response;
    try {
      response = await _client
          .get(
            Uri.parse('$_results$path'),
            headers: const {
              'User-Agent': '${AppInfo.appName}/${AppInfo.version}',
            },
          )
          .timeout(timeout);
    } on TimeoutException {
      throw const AutoEqException(AutoEqFailure.offline, 'Timed out');
    } on SocketException catch (error) {
      throw AutoEqException(AutoEqFailure.offline, error.message);
    } on http.ClientException catch (error) {
      throw AutoEqException(AutoEqFailure.offline, error.message);
    }
    if (response.statusCode != 200) {
      throw AutoEqException(
        AutoEqFailure.unavailable,
        'HTTP ${response.statusCode}',
      );
    }
    if (response.bodyBytes.length > maxBytes) {
      throw const AutoEqException(AutoEqFailure.unavailable, 'Too large');
    }
    return response.bodyBytes;
  }
}
