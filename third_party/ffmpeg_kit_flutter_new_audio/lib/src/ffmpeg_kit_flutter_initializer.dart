/*
 * Copyright (c) 2019-2021 Taner Sener
 *
 * This file is part of FFmpegKit.
 *
 * FFmpegKit is free software: you can redistribute it and/or modify
 * it under the terms of the GNU Lesser General Public License as published by
 * the Free Software Foundation, either version 3 of the License, or
 * (at your option) any later version.
 *
 * FFmpegKit is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU Lesser General Public License for more details.
 *
 * You should have received a copy of the GNU Lesser General Public License
 * along with FFmpegKit.  If not, see <http://www.gnu.org/licenses/>.
 */

import 'dart:io';

import 'package:ffmpeg_kit_flutter_new_platform_interface/ffmpeg_kit_flutter_new_platform_interface.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../abstract_session.dart';
import '../ffmpeg_kit_config.dart';
import '../ffmpeg_session.dart';
import '../ffmpeg_session_complete_callback.dart';
import '../ffprobe_session.dart';
import '../ffprobe_session_complete_callback.dart';
import '../level.dart';
import '../log_callback.dart';
import '../log_redirection_strategy.dart';
import '../media_information_session.dart';
import '../media_information_session_complete_callback.dart';
import '../session.dart';
import '../statistics.dart';
import '../statistics_callback.dart';
import 'ffmpeg_kit_factory.dart';

class FFmpegKitInitializer {
  static FFmpegKitPlatform _platform = FFmpegKitPlatform.instance;
  static const EventChannel _eventChannel = const EventChannel(
    'flutter.arthenica.com/ffmpeg_kit_event',
  );

  static FFmpegKitInitializer _instance = new FFmpegKitInitializer();

  static Future<void>? _setup;

  static Future<bool> initialize() async {
    final setup = _setup ??= _instance._initialize();
    try {
      await setup;
    } catch (_) {
      if (identical(_setup, setup)) {
        _setup = null;
      }
      rethrow;
    }
    return true;
  }

  void _onEvent(dynamic event) {
    if (event is Map<dynamic, dynamic>) {
      final Map<String, dynamic> eventMap = event.cast<String, dynamic>();
      final Map<dynamic, dynamic>? logEvent =
          eventMap['FFmpegKitLogCallbackEvent'];
      final Map<dynamic, dynamic>? statisticsEvent =
          eventMap['FFmpegKitStatisticsCallbackEvent'];
      final Map<dynamic, dynamic>? completeEvent =
          eventMap['FFmpegKitCompleteCallbackEvent'];

      if (logEvent != null) {
        _processLogCallbackEvent(logEvent);
      }

      if (statisticsEvent != null) {
        _processStatisticsCallbackEvent(statisticsEvent);
      }

      if (completeEvent != null) {
        _processCompleteCallbackEvent(completeEvent);
      }
    }
  }

  void _onError(Object error) {
    print('Event error: $error');
  }

  void _processLogCallbackEvent(Map<dynamic, dynamic> event) {
    final log = FFmpegKitFactory.mapToLog(event);
    final int sessionId = event["sessionId"];
    final int level = event["level"];
    final String text = event["message"];
    final int activeLogLevel = FFmpegKitConfig.getLogLevel();
    var globalCallbackDefined = false;
    var sessionCallbackDefined = false;
    LogRedirectionStrategy activeLogRedirectionStrategy =
        FFmpegKitConfig.getLogRedirectionStrategy();

    // avLogStderr logs are always redirected
    if ((activeLogLevel == Level.avLogQuiet && level != Level.avLogStderr) ||
        level > activeLogLevel) {
      // LOG NEITHER PRINTED NOR FORWARDED
      return;
    }

    activeLogRedirectionStrategy =
        FFmpegKitFactory.getLogRedirectionStrategy(sessionId) ??
        activeLogRedirectionStrategy;
    final LogCallback? logCallback = FFmpegKitFactory.getLogCallback(sessionId);

    if (logCallback != null) {
      sessionCallbackDefined = true;

      try {
        // NOTIFY SESSION CALLBACK DEFINED
        logCallback(log);
      } on Exception catch (e, stack) {
        print("Exception thrown inside session log callback. $e");
        print(stack);
      }
    }

    final globalLogCallbackFunction = FFmpegKitFactory.getGlobalLogCallback();
    if (globalLogCallbackFunction != null) {
      globalCallbackDefined = true;

      try {
        // NOTIFY GLOBAL CALLBACK DEFINED
        globalLogCallbackFunction(log);
      } on Exception catch (e, stack) {
        print("Exception thrown inside global log callback. $e");
        print(stack);
      }
    }

    // EXECUTE THE LOG STRATEGY
    switch (activeLogRedirectionStrategy) {
      case LogRedirectionStrategy.neverPrintLogs:
        {
          return;
        }
      case LogRedirectionStrategy.printLogsWhenGlobalCallbackNotDefined:
        {
          if (globalCallbackDefined) {
            return;
          }
        }
        break;
      case LogRedirectionStrategy.printLogsWhenSessionCallbackNotDefined:
        {
          if (sessionCallbackDefined) {
            return;
          }
        }
        break;
      case LogRedirectionStrategy.printLogsWhenNoCallbacksDefined:
        {
          if (globalCallbackDefined || sessionCallbackDefined) {
            return;
          }
        }
        break;
      case LogRedirectionStrategy.alwaysPrintLogs:
        {}
        break;
    }

    // PRINT LOGS
    switch (level) {
      case Level.avLogQuiet:
        {
          // PRINT NO OUTPUT
        }
        break;
      default:
        {
          _printToStdout(text);
        }
    }
  }

  bool _stdoutFailed = false;
  bool _listeningToStdoutDone = false;

  // dart:io reports a failed stdout write later, as an error on stdout.done,
  // and that error is uncaught unless something listens. A Windows GUI app
  // started without redirected output has no stdout handle, so every write
  // there fails.
  void _printToStdout(String text) {
    if (_stdoutFailed) {
      return;
    }
    if (!_listeningToStdoutDone) {
      _listeningToStdoutDone = true;
      stdout.done.catchError((Object _) {
        _stdoutFailed = true;
      });
    }
    stdout.write(text);
  }

  void _processStatisticsCallbackEvent(Map<dynamic, dynamic> event) {
    final Statistics statistics = FFmpegKitFactory.mapToStatistics(event);
    final int sessionId = event["sessionId"];

    final StatisticsCallback? statisticsCallback =
        FFmpegKitFactory.getStatisticsCallback(sessionId);
    if (statisticsCallback != null) {
      try {
        // NOTIFY SESSION CALLBACK DEFINED
        statisticsCallback(statistics);
      } on Exception catch (e, stack) {
        print("Exception thrown inside session statistics callback. $e");
        print(stack);
      }
    }

    final globalStatisticsCallbackFunction =
        FFmpegKitFactory.getGlobalStatisticsCallback();
    if (globalStatisticsCallbackFunction != null) {
      try {
        // NOTIFY GLOBAL CALLBACK DEFINED
        globalStatisticsCallbackFunction(statistics);
      } on Exception catch (e, stack) {
        print("Exception thrown inside global statistics callback. $e");
        print(stack);
      }
    }
  }

  void _processCompleteCallbackEvent(Map<dynamic, dynamic> event) {
    final int sessionId = event["sessionId"];
    final AbstractSession? started = FFmpegKitFactory.removeActiveSession(
      sessionId,
    );
    // Android, iOS and macOS send the whole session; Linux and Windows send
    // its id, so it's looked up, which fails once the history has dropped it.
    final Future<Session?> found = event.containsKey("createTime")
        ? Future<Session?>.value(FFmpegKitFactory.mapToSession(event))
        : FFmpegKitConfig.getSession(sessionId).catchError((Object _) => null);

    found
        .then((Session? current) {
          if (started != null && current != null) {
            started.setStartTime(current.getStartTime());
            if (started is MediaInformationSession &&
                current is MediaInformationSession) {
              started.setMediaInformation(current.getMediaInformation());
            }
          }
          // Android, iOS and macOS release the native session once the object
          // made at its creation is collected, so the callbacks must get that
          // object, which the app may keep, rather than [current].
          final Session? session = started ?? current;
          if (session != null) {
            if (session.isFFmpeg()) {
              final ffmpegSession = session as FFmpegSession;
              final FFmpegSessionCompleteCallback? completeCallback =
                  ffmpegSession.getCompleteCallback();

              if (completeCallback != null) {
                try {
                  // NOTIFY SESSION CALLBACK DEFINED
                  completeCallback(ffmpegSession);
                } on Exception catch (e, stack) {
                  print(
                    "Exception thrown inside session complete callback. $e",
                  );
                  print(stack);
                }
              }

              final globalFFmpegSessionCompleteCallback =
                  FFmpegKitFactory.getGlobalFFmpegSessionCompleteCallback();
              if (globalFFmpegSessionCompleteCallback != null) {
                try {
                  // NOTIFY GLOBAL CALLBACK DEFINED
                  globalFFmpegSessionCompleteCallback(ffmpegSession);
                } on Exception catch (e, stack) {
                  print("Exception thrown inside global complete callback. $e");
                  print(stack);
                }
              }
            } else if (session.isFFprobe()) {
              final ffprobeSession = session as FFprobeSession;
              final FFprobeSessionCompleteCallback? completeCallback =
                  ffprobeSession.getCompleteCallback();

              if (completeCallback != null) {
                try {
                  // NOTIFY SESSION CALLBACK DEFINED
                  completeCallback(ffprobeSession);
                } on Exception catch (e, stack) {
                  print(
                    "Exception thrown inside session complete callback. $e",
                  );
                  print(stack);
                }
              }

              final globalFFprobeSessionCompleteCallback =
                  FFmpegKitFactory.getGlobalFFprobeSessionCompleteCallback();
              if (globalFFprobeSessionCompleteCallback != null) {
                try {
                  // NOTIFY GLOBAL CALLBACK DEFINED
                  globalFFprobeSessionCompleteCallback(ffprobeSession);
                } on Exception catch (e, stack) {
                  print("Exception thrown inside global complete callback. $e");
                  print(stack);
                }
              }
            } else if (session.isMediaInformation()) {
              final mediaInformationSession =
                  session as MediaInformationSession;
              final MediaInformationSessionCompleteCallback? completeCallback =
                  mediaInformationSession.getCompleteCallback();

              if (completeCallback != null) {
                try {
                  // NOTIFY SESSION CALLBACK DEFINED
                  completeCallback(mediaInformationSession);
                } on Exception catch (e, stack) {
                  print(
                    "Exception thrown inside session complete callback. $e",
                  );
                  print(stack);
                }
              }

              final globalMediaInformationSessionCompleteCallback =
                  // ignore: lines_longer_than_80_chars
                  FFmpegKitFactory.getGlobalMediaInformationSessionCompleteCallback();
              if (globalMediaInformationSessionCompleteCallback != null) {
                try {
                  // NOTIFY GLOBAL CALLBACK DEFINED
                  globalMediaInformationSessionCompleteCallback(
                    mediaInformationSession,
                  );
                } on Exception catch (e, stack) {
                  print("Exception thrown inside global complete callback. $e");
                  print(stack);
                }
              }
            }
          }
        })
        .whenComplete(() => _releaseCallbacks(sessionId));
  }

  // Log and statistics events sent before the completion can arrive after it,
  // so their callbacks stay until the native side holds no more messages for
  // the session.
  Future<void> _releaseCallbacks(int sessionId) async {
    FFmpegKitFactory.removeCompleteCallbacks(sessionId);
    final deadline = DateTime.now().add(
      const Duration(
        milliseconds:
            AbstractSession.defaultTimeoutForAsynchronousMessagesInTransmit,
      ),
    );
    try {
      while ((await FFmpegKitConfig.messagesInTransmit(sessionId) ?? 0) > 0 &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    } catch (_) {}
    FFmpegKitFactory.removeLogAndStatisticsCallbacks(sessionId);
  }

  Future<int?> _getLogLevel() async {
    try {
      // const MethodChannel _channel =
      // const MethodChannel('flutter.arthenica.com/ffmpeg_kit');
      // return await _channel.invokeMethod<int>('getLogLevel');

      return await _platform.ffmpegKitFlutterInitializerGetLogLevel();
    } on PlatformException catch (e, stack) {
      print("Plugin _getLogLevel error: ${e.message}");
      return Future.error("_getLogLevel failed.", stack);
    }
  }

  bool _listeningToEvents = false;

  // Runs again after a failure, so it listens to the event channel only once.
  // It must not call the public methods: they await initialize(), which waits
  // for this setup to finish.
  Future<void> _initialize() async {
    debugPrint("Loading ffmpeg-kit-flutter.");

    if (!_listeningToEvents) {
      _eventChannel.receiveBroadcastStream().listen(
        _onEvent,
        onError: _onError,
      );
      _listeningToEvents = true;
    }

    final logLevel = await _getLogLevel();
    if (logLevel != null) {
      FFmpegKitFactory.setLogLevel(logLevel);
    }

    final version = FFmpegKitFactory.getVersion();
    final platform = await _platform.ffmpegKitConfigGetPlatform();
    final arch = await _platform.archDetectGetArch();
    final packageName = await _platform.getPackageName();
    await _platform.ffmpegKitConfigEnableRedirection();
    final isLTS = await _platform.ffmpegKitConfigIsLTSBuild();
    final isLTSPostfix = isLTS == true ? "-lts" : "";

    final fullVersion = "$platform-$packageName-$arch-$version$isLTSPostfix";
    print("Loaded ffmpeg-kit-flutter-$fullVersion.");
  }
}
