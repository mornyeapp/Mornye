#ifndef RUNNER_DOLBY_MEDIA_PLAYER_H_
#define RUNNER_DOLBY_MEDIA_PLAYER_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>
#include <mmdeviceapi.h>
#include <wrl/client.h>

#include <atomic>
#include <cstdint>
#include <map>
#include <memory>
#include <mutex>
#include <optional>
#include <string>
#include <thread>

#include "dolby_decoder_level.h"

struct DolbyMediaPlayer;
// From endpointvolume.h, which dolby_media_player.cpp includes.
struct IAudioEndpointVolume;
struct IAudioEndpointVolumeCallback;

// Plays songs through the Media Foundation media engine, the engine behind
// the Windows Media Player app, so Windows decodes Dolby audio itself
// (E-AC-3 with Atmos, and AC-4 where the PC has its decoder) and renders
// Atmos through the system's spatial sound: Dolby Atmos for headphones,
// for built-in speakers, or for home theater. libmpv decodes those songs
// to plain channels and drops the Atmos objects.
//
// Answers lib/services/windows_media_playback_deck.dart on
// `com.zarz.mornye/windows_media_player`; each player reports to
// `com.zarz.mornye/windows_media_player/events/<playerId>`.
class DolbyMediaPlayers {
 public:
  explicit DolbyMediaPlayers(flutter::BinaryMessenger* messenger);
  ~DolbyMediaPlayers();
  DolbyMediaPlayers(const DolbyMediaPlayers&) = delete;
  DolbyMediaPlayers& operator=(const DolbyMediaPlayers&) = delete;

 private:
  static LRESULT CALLBACK WindowProc(HWND window, UINT message, WPARAM wparam,
                                     LPARAM lparam);

  void HandleCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  // Runs on the platform thread for an event the engine posted.
  void OnEngineEvent(uint64_t serial, LPARAM packed);

  // The default output changed: tells Dart at once, and reloads the Dolby
  // songs once the change has settled.
  void OnOutputChanged();
  void OnOutputSettled();

  // Follows the volume of the default output, which exclusive mode bypasses
  // where Windows applies it in software, and tells Dart of each change.
  void WatchOutputVolume(IMMDevice* device);
  void OnOutputVolume();
  flutter::EncodableMap OutputVolume();

  // Measures how loud Windows plays a Dolby song (dolby_loudness.h) on a
  // thread of its own, one song at a time, and answers Dart when it is done.
  void MeasureLoudness(
      const std::wstring& path, bool ac4,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void OnLoudnessMeasured();

  DolbyMediaPlayer* Find(const std::string& id);
  DolbyMediaPlayer* FindSerial(uint64_t serial);
  void Create(
      const std::string& id,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);
  void Dispose(const std::string& id);
  // Loads the player's song again where it was, so its decoder picks up a
  // new Dolby loudness. Dart sees no change of state. False when the player
  // had nothing to reload.
  bool Reload(DolbyMediaPlayer& player);

  flutter::BinaryMessenger* messenger_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  // Message-only window: engine events arrive on Media Foundation threads
  // and are posted here, so the channels are only used on this thread.
  HWND window_ = nullptr;
  bool media_foundation_ = false;
  // Reports changes of the default output device to window_.
  Microsoft::WRL::ComPtr<IMMDeviceEnumerator> devices_;
  Microsoft::WRL::ComPtr<IMMNotificationClient> output_watch_;
  // The default output as last told to Dart.
  std::string output_id_;
  std::string output_name_;
  // The default output's volume control, and the state last told to Dart.
  Microsoft::WRL::ComPtr<IAudioEndpointVolume> output_volume_;
  Microsoft::WRL::ComPtr<IAudioEndpointVolumeCallback> volume_watch_;
  flutter::EncodableMap volume_sent_;
  // How many Dolby decoders play at the chosen loudness, and that choice.
  int level_decoders_ = 0;
  DolbyLoudness loudness_ = DolbyLoudness::kMatchMusic;
  std::map<std::string, std::unique_ptr<DolbyMediaPlayer>> players_;
  uint64_t next_serial_ = 1;
  // The loudness measurement running, Dart's call waiting for it, and its
  // answer, handed from the measuring thread to this one.
  std::thread loudness_thread_;
  std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
      loudness_result_;
  std::atomic<bool> stop_loudness_{false};
  std::mutex loudness_mutex_;
  std::optional<double> measured_loudness_;
};

#endif  // RUNNER_DOLBY_MEDIA_PLAYER_H_
