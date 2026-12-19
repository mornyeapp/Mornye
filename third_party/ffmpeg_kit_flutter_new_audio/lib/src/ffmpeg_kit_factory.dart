/*
 * Copyright (c) 2019-2022 Taner Sener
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

import 'package:flutter/services.dart';

import '../abstract_session.dart';
import '../ffmpeg_session_complete_callback.dart';
import '../ffprobe_session_complete_callback.dart';
import '../level.dart';
import '../log.dart';
import '../log_callback.dart';
import '../log_redirection_strategy.dart';
import '../media_information.dart';
import '../media_information_session_complete_callback.dart';
import '../session.dart';
import '../statistics.dart';
import '../statistics_callback.dart';

final ffmpegSessionCompleteCallbackMap =
    new Map<int, FFmpegSessionCompleteCallback>();
final ffprobeSessionCompleteCallbackMap =
    new Map<int, FFprobeSessionCompleteCallback>();
final mediaInformationSessionCompleteCallbackMap =
    new Map<int, MediaInformationSessionCompleteCallback>();
final logCallbackMap = new Map<int, LogCallback>();
final statisticsCallbackMap = new Map<int, StatisticsCallback>();
final logRedirectionStrategyMap = new Map<int, LogRedirectionStrategy>();

// Sessions started asynchronously, until their completion event arrives. The
// native side can drop a running session from its history, so a completion
// can't always be matched to its session there.
final activeSessionMap = new Map<int, AbstractSession>();

class FFmpegKitFactory {
  static int _logLevel = Level.avLogTrace;
  static const _methodChannel = MethodChannel(
    'flutter.arthenica.com/ffmpeg_kit',
  );
  static final _releaseOnCollect = Finalizer<int>(_releaseNativeSession);
  static LogCallback? _logCallback;
  static StatisticsCallback? _statisticsCallback;
  static FFmpegSessionCompleteCallback? _ffmpegSessionCompleteCallback;
  static FFprobeSessionCompleteCallback? _ffprobeSessionCompleteCallback;
  static MediaInformationSessionCompleteCallback?
      _mediaInformationSessionCompleteCallback;

  static Statistics mapToStatistics(Map<dynamic, dynamic> statisticsMap) =>
      new Statistics(
        statisticsMap["sessionId"].toInt(),
        statisticsMap["videoFrameNumber"].toInt(),
        statisticsMap["videoFps"],
        statisticsMap["videoQuality"],
        statisticsMap["size"].toInt(),
        statisticsMap["time"].toInt(),
        statisticsMap["bitrate"],
        statisticsMap["speed"],
      );

  static Log mapToLog(Map<dynamic, dynamic> logMap) =>
      new Log(logMap["sessionId"], logMap["level"], logMap["message"]);

  static Session mapToSession(Map<dynamic, dynamic> sessionMap) {
    switch (sessionMap["type"]) {
      case 2:
        return AbstractSession.createFFprobeSessionFromMap(sessionMap);
      case 3:
        return AbstractSession.createMediaInformationSessionFromMap(sessionMap);
      case 1:
      default:
        return AbstractSession.createFFmpegSessionFromMap(sessionMap);
    }
  }

  static Session? mapToNullableSession(Map<dynamic, dynamic>? sessionMap) {
    if (sessionMap != null) {
      switch (sessionMap["type"]) {
        case 2:
          return AbstractSession.createFFprobeSessionFromMap(sessionMap);
        case 3:
          return AbstractSession.createMediaInformationSessionFromMap(
            sessionMap,
          );
        case 1:
        default:
          return AbstractSession.createFFmpegSessionFromMap(sessionMap);
      }
    } else {
      return null;
    }
  }

  static MediaInformation? mapToNullableMediaInformation(
    Map<dynamic, dynamic>? mediaInformationMap,
  ) {
    if (mediaInformationMap != null) {
      return new MediaInformation(mediaInformationMap);
    } else {
      return null;
    }
  }

  static String getVersion() => "8.0.0";

  static int getLogLevel() => _logLevel;

  static void setLogLevel(int logLevel) {
    _logLevel = logLevel;
  }

  static LogRedirectionStrategy? getLogRedirectionStrategy(int? sessionId) =>
      logRedirectionStrategyMap[sessionId];

  static void setLogRedirectionStrategy(
    int? sessionId,
    LogRedirectionStrategy? logRedirectionStrategy,
  ) {
    if (sessionId != null && logRedirectionStrategy != null) {
      logRedirectionStrategyMap[sessionId] = logRedirectionStrategy;
    }
  }

  static LogCallback? getLogCallback(int? sessionId) =>
      logCallbackMap[sessionId];

  static void setLogCallback(int? sessionId, LogCallback? logCallback) {
    if (sessionId != null && logCallback != null) {
      logCallbackMap[sessionId] = logCallback;
    }
  }

  static LogCallback? getGlobalLogCallback() => _logCallback;

  static void setGlobalLogCallback(LogCallback? logCallback) {
    _logCallback = logCallback;
  }

  static StatisticsCallback? getStatisticsCallback(int? sessionId) =>
      statisticsCallbackMap[sessionId];

  static void setStatisticsCallback(
    int? sessionId,
    StatisticsCallback? statisticsCallback,
  ) {
    if (sessionId != null && statisticsCallback != null) {
      statisticsCallbackMap[sessionId] = statisticsCallback;
    }
  }

  static StatisticsCallback? getGlobalStatisticsCallback() =>
      _statisticsCallback;

  static void setGlobalStatisticsCallback(
    StatisticsCallback? statisticsCallback,
  ) {
    _statisticsCallback = statisticsCallback;
  }

  static FFmpegSessionCompleteCallback? getFFmpegSessionCompleteCallback(
    int? sessionId,
  ) =>
      ffmpegSessionCompleteCallbackMap[sessionId];

  static void setFFmpegSessionCompleteCallback(
    int? sessionId,
    FFmpegSessionCompleteCallback? completeCallback,
  ) {
    if (sessionId != null && completeCallback != null) {
      ffmpegSessionCompleteCallbackMap[sessionId] = completeCallback;
    }
  }

  static FFmpegSessionCompleteCallback?
      getGlobalFFmpegSessionCompleteCallback() =>
          _ffmpegSessionCompleteCallback;

  static void setGlobalFFmpegSessionCompleteCallback(
    FFmpegSessionCompleteCallback? completeCallback,
  ) {
    _ffmpegSessionCompleteCallback = completeCallback;
  }

  static FFprobeSessionCompleteCallback? getFFprobeSessionCompleteCallback(
    int? sessionId,
  ) =>
      ffprobeSessionCompleteCallbackMap[sessionId];

  static void setFFprobeSessionCompleteCallback(
    int? sessionId,
    FFprobeSessionCompleteCallback? completeCallback,
  ) {
    if (sessionId != null && completeCallback != null) {
      ffprobeSessionCompleteCallbackMap[sessionId] = completeCallback;
    }
  }

  static FFprobeSessionCompleteCallback?
      getGlobalFFprobeSessionCompleteCallback() =>
          _ffprobeSessionCompleteCallback;

  static void setGlobalFFprobeSessionCompleteCallback(
    FFprobeSessionCompleteCallback? completeCallback,
  ) {
    _ffprobeSessionCompleteCallback = completeCallback;
  }

  static MediaInformationSessionCompleteCallback?
      getMediaInformationSessionCompleteCallback(int? sessionId) =>
          mediaInformationSessionCompleteCallbackMap[sessionId];

  static void setMediaInformationSessionCompleteCallback(
    int? sessionId,
    MediaInformationSessionCompleteCallback? completeCallback,
  ) {
    if (sessionId != null && completeCallback != null) {
      mediaInformationSessionCompleteCallbackMap[sessionId] = completeCallback;
    }
  }

  static MediaInformationSessionCompleteCallback?
      getGlobalMediaInformationSessionCompleteCallback() =>
          _mediaInformationSessionCompleteCallback;

  static void setGlobalMediaInformationSessionCompleteCallback(
    MediaInformationSessionCompleteCallback? completeCallback,
  ) {
    _mediaInformationSessionCompleteCallback = completeCallback;
  }

  static void addActiveSession(AbstractSession session) {
    final sessionId = session.getSessionId();
    if (sessionId != null) {
      activeSessionMap[sessionId] = session;
    }
  }

  static AbstractSession? removeActiveSession(int? sessionId) =>
      activeSessionMap.remove(sessionId);

  static void removeCompleteCallbacks(int sessionId) {
    ffmpegSessionCompleteCallbackMap.remove(sessionId);
    ffprobeSessionCompleteCallbackMap.remove(sessionId);
    mediaInformationSessionCompleteCallbackMap.remove(sessionId);
  }

  static void removeLogAndStatisticsCallbacks(int sessionId) {
    logCallbackMap.remove(sessionId);
    statisticsCallbackMap.remove(sessionId);
    logRedirectionStrategyMap.remove(sessionId);
  }

  // The Android, iOS and macOS plugins keep the native session until
  // [session] is collected.
  static void releaseWhenCollected(Session session) {
    final sessionId = session.getSessionId();
    if (sessionId != null) {
      _releaseOnCollect.attach(session, sessionId);
    }
  }

  static void _releaseNativeSession(int sessionId) {
    _methodChannel.invokeMethod<void>('releaseSession', {
      'sessionId': sessionId,
    }).catchError((Object _) {}, test: (e) => e is MissingPluginException);
  }

  static DateTime? validDate(int? time) {
    if (time == null || time <= 0) {
      return null;
    } else {
      return DateTime.fromMillisecondsSinceEpoch(time, isUtc: false);
    }
  }
}
