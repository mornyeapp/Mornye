#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>
#include <optional>
#include <set>
#include <string>
#include <vector>

#include "dolby_media_player.h"
#include "taskbar_controls.h"
#include "tray_card.h"
#include "win32_window.h"
#include "window_frame.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();
  static constexpr ULONG_PTR kOpenAudioMessage = 0x4D415544;
  void OpenAudioFiles(const std::vector<std::string>& paths);
  static constexpr ULONG_PTR kAppActionMessage = 0x4D414354;
  // Runs an action of the Jump List, or keeps it until the app is ready.
  void RunAppAction(const std::string& action);
  // Puts the window, before it shows, where the last launch left it.
  void RestorePlacement();

 protected:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // Answers the window channel (lib/widgets/desktop/desktop_window.dart).
  void HandleWindowCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  // Turns the window into a small frameless panel of |width| x |height|
  // logical pixels that stays above other windows, or resizes the panel
  // when it already shows. It keeps its top-left corner when it resizes
  // and opens where it last sat (first at the top right of the screen).
  bool OpenMiniPlayer(double width, double height);

  // Returns the window to the frame, size and place it had before.
  void CloseMiniPlayer();

  void StartDrag();

  // Keeps the full window's size and place for the next launch, also while
  // the mini player or full screen shows.
  void SavePlacement();

  // The holiday icon on the window and in the taskbar, or the usual one.
  void SetHolidayIcon(bool on);

  void AddTrayIcon(HWND window);
  void RemoveTrayIcon(HWND window);
  // Asks the app for the card, then shows the menu with it on top, or with
  // rows of text alone when there is none in time.
  void OpenTrayMenu(HWND window);
  void ShowTrayMenu(HWND window);

  bool SetWindowMode(const std::string& mode);
  void NotifyWindowMode();
  void FitFullScreen();
  void ZoomWindow();

  // Gives the native title bar and window border the app's color |rgb|
  // (0xRRGGBB), with light caption buttons when |dark|.
  void SetTitleBarColor(int rgb, bool dark);
  void ApplyTitleBarColor();

  // Whether the window now shows the frame without a title bar, where the
  // page reaches the top edge and draws the window buttons
  // (lib/widgets/desktop/desktop_window_buttons.dart).
  bool HasPageFrame() const;
  // The hit test code of a screen point in that frame's client area:
  // a window button, the top resize edge, or HTCLIENT for the page.
  LRESULT PageFrameHitTest(POINT screen);
  // Handles the mouse over the window buttons. Windows never tells the page,
  // as it opens the window layouts only over a button it knows about.
  bool HandleWindowButtonMouse(UINT message, WPARAM hit);
  void SetWindowButtonState(LRESULT hovered, LRESULT pressed);
  flutter::EncodableValue WindowFrame() const;
  void NotifyWindowFrame();
  void ShowSystemMenu();
  // Lets the points of |PageFrameHitTest| through the Flutter view, which
  // covers the whole client area.
  static LRESULT CALLBACK PassFrameHits(HWND view, UINT message, WPARAM wparam,
                                        LPARAM lparam, UINT_PTR id,
                                        DWORD_PTR window);

  flutter::DartProject project_;

  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> audio_channel_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> taskbar_channel_;
  std::unique_ptr<TaskbarControls> taskbar_controls_;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      app_action_channel_;
  bool app_actions_ready_ = false;
  std::string pending_app_action_;
  // Windows media engine players for Dolby songs
  // (lib/services/windows_media_playback_deck.dart).
  std::unique_ptr<DolbyMediaPlayers> dolby_media_players_;
  flutter::EncodableList pending_audio_;
  bool audio_ready_ = false;
  std::set<int> hot_keys_;
  HPOWERNOTIFY sleep_notice_ = nullptr;
  std::optional<flutter::EncodableValue> tray_menu_;
  bool tray_visible_ = false;
  bool tray_quitting_ = false;
  std::optional<TrayCard> tray_card_;
  POINT tray_point_ = {};
  UINT tray_dpi_ = 96;
  int tray_request_ = 0;

  int startup_redraws_left_ = 0;
  bool start_maximized_ = false;

  bool mini_player_ = false;
  WINDOWPLACEMENT mini_player_restore_placement_ = {};
  LONG_PTR mini_player_restore_style_ = 0;

  // Where the mini player last sat, by its top-left corner.
  std::optional<POINT> mini_player_origin_;

  std::string window_mode_ = "windowed";
  LONG_PTR windowed_style_ = 0;
  LONG_PTR windowed_ex_style_ = 0;
  WINDOWPLACEMENT fullscreen_restore_placement_ = {};

  std::optional<COLORREF> title_bar_color_;
  bool title_bar_dark_ = false;

  bool page_frame_ = false;
  bool snap_layouts_ = false;
  bool maximized_ = false;
  window_frame::Buttons window_buttons_;
  // HTMINBUTTON, HTMAXBUTTON, HTCLOSE, or HTNOWHERE for none.
  LRESULT hovered_button_ = HTNOWHERE;
  LRESULT pressed_button_ = HTNOWHERE;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
