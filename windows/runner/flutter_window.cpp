#include "flutter_window.h"

#include <commctrl.h>
#include <dwmapi.h>
#include <flutter/standard_method_codec.h>
#include <shellapi.h>
#include <tlhelp32.h>
#include <windowsx.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <optional>
#include <string>
#include <variant>

#include "flutter/generated_plugin_registrant.h"
#include "utils.h"

namespace {

// Smallest client area, in logical pixels, that the desktop layouts support.
constexpr int kMinimumClientWidth = 800;
constexpr int kMinimumClientHeight = 600;

// Gap, in logical pixels, between a new mini player and the screen corner.
constexpr int kMiniPlayerScreenInset = 16;

// Frames asked for after the window first shows, and the time between them.
constexpr UINT_PTR kStartupRedrawTimer = 0x4D52;
constexpr UINT kStartupRedrawIntervalMs = 250;
constexpr int kStartupRedraws = 8;

// DWM window attributes, by number so older SDKs build. The two colors need
// Windows 11; earlier systems refuse them and keep their own caption.
constexpr DWORD kDwmUseImmersiveDarkMode = 20;
constexpr DWORD kDwmBorderColor = 34;
constexpr DWORD kDwmCaptionColor = 35;

// Flutter turns semantics on when any program asks the view for an
// accessibility object, and its bridge can then crash on an update
// (flutter/flutter#175041). Only a screen reader gets the answer.
constexpr UINT_PTR kAccessibilityGateId = 0x4D41;
constexpr ULONGLONG kAssistiveCheckIntervalMs = 2000;
constexpr LONG kUiaRootObjectId = -25;

// Narrator, Voice Access, NVDA, JAWS and ZoomText, by process name. The
// system's screen reader flag is not trusted: it can stay set with none.
constexpr const wchar_t* kScreenReaders[] = {
    L"Narrator.exe", L"VoiceAccess.exe", L"nvda.exe", L"jfw.exe", L"Zt.exe"};

// The first of |kScreenReaders| that runs, or null.
const wchar_t* RunningScreenReader() {
  const HANDLE snapshot = ::CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
  if (snapshot == INVALID_HANDLE_VALUE) return nullptr;
  PROCESSENTRY32W entry = {};
  entry.dwSize = sizeof(entry);
  const wchar_t* found = nullptr;
  for (BOOL more = ::Process32FirstW(snapshot, &entry);
       more && found == nullptr; more = ::Process32NextW(snapshot, &entry)) {
    for (const wchar_t* reader : kScreenReaders) {
      if (::_wcsicmp(entry.szExeFile, reader) == 0) found = reader;
    }
  }
  ::CloseHandle(snapshot);
  return found;
}

// Appends a line to mornye-accessibility.log in the temp folder, so a crash
// report can say what the gate decided and why.
void LogAccessibility(const std::wstring& text) {
  wchar_t path[MAX_PATH];
  const DWORD length = ::GetTempPathW(MAX_PATH, path);
  if (length == 0 || length > MAX_PATH - 32) return;
  ::wcscat_s(path, L"mornye-accessibility.log");
  const HANDLE file =
      ::CreateFileW(path, FILE_APPEND_DATA, FILE_SHARE_READ, nullptr,
                    OPEN_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE) return;
  SYSTEMTIME now;
  ::GetSystemTime(&now);
  char line[320];
  const int size =
      ::_snprintf_s(line, sizeof(line), _TRUNCATE,
                    "%04hu-%02hu-%02huT%02hu:%02hu:%02huZ pid=0x%lX %ls\r\n",
                    now.wYear, now.wMonth, now.wDay, now.wHour, now.wMinute,
                    now.wSecond, ::GetCurrentProcessId(), text.c_str());
  DWORD written = 0;
  if (size > 0) {
    ::WriteFile(file, line, static_cast<DWORD>(size), &written, nullptr);
  }
  ::CloseHandle(file);
}

// MORNYE_ACCESSIBILITY=1 or 0 overrides the check.
bool AccessibilityWanted() {
  static ULONGLONG checked_at = 0;
  static bool wanted = false;
  static std::wstring logged;
  const ULONGLONG now = ::GetTickCount64();
  if (checked_at != 0 && now - checked_at < kAssistiveCheckIntervalMs) {
    return wanted;
  }
  checked_at = now;
  wchar_t forced[8];
  const DWORD length =
      ::GetEnvironmentVariableW(L"MORNYE_ACCESSIBILITY", forced, 8);
  std::wstring reason;
  if (length == 1 && (forced[0] == L'1' || forced[0] == L'0')) {
    wanted = forced[0] == L'1';
    reason = wanted ? L"MORNYE_ACCESSIBILITY=1" : L"MORNYE_ACCESSIBILITY=0";
  } else {
    const wchar_t* reader = RunningScreenReader();
    wanted = reader != nullptr;
    reason = wanted ? reader : L"no screen reader";
  }
  BOOL flag = FALSE;
  ::SystemParametersInfoW(SPI_GETSCREENREADER, 0, &flag, 0);
  const std::wstring entry =
      std::wstring(wanted ? L"answered: " : L"refused: ") + reason +
      (flag ? L", screen reader flag on" : L", screen reader flag off");
  if (entry != logged) {
    logged = entry;
    LogAccessibility(entry);
  }
  return wanted;
}

LRESULT CALLBACK AccessibilityGate(HWND window, UINT message, WPARAM wparam,
                                   LPARAM lparam, UINT_PTR id, DWORD_PTR) {
  if (message == WM_GETOBJECT) {
    // Only the lower 32 bits of lparam hold the object id.
    const DWORD object_id = static_cast<DWORD>(static_cast<DWORD_PTR>(lparam));
    const bool asks_for_tree =
        object_id == static_cast<DWORD>(OBJID_CLIENT) ||
        object_id == static_cast<DWORD>(kUiaRootObjectId);
    if (asks_for_tree && !AccessibilityWanted()) return 0;
  } else if (message == WM_NCDESTROY) {
    ::RemoveWindowSubclass(window, AccessibilityGate, id);
  }
  return ::DefSubclassProc(window, message, wparam, lparam);
}

// Reads a number from the call arguments, or |fallback| when it is missing.
double NumberArgument(const flutter::EncodableValue* arguments,
                      const char* key, double fallback) {
  const auto* map = std::get_if<flutter::EncodableMap>(arguments);
  if (map == nullptr) {
    return fallback;
  }
  auto entry = map->find(flutter::EncodableValue(key));
  if (entry == map->end()) {
    return fallback;
  }
  if (const auto* value = std::get_if<double>(&entry->second)) {
    return *value;
  }
  if (const auto* value = std::get_if<int32_t>(&entry->second)) {
    return *value;
  }
  return fallback;
}

std::string StringArgument(const flutter::EncodableValue* arguments,
                           const char* key) {
  if (arguments == nullptr) return {};
  const auto* map = std::get_if<flutter::EncodableMap>(arguments);
  if (map == nullptr) return {};
  const auto entry = map->find(flutter::EncodableValue(key));
  if (entry == map->end()) return {};
  const auto* value = std::get_if<std::string>(&entry->second);
  return value == nullptr ? std::string() : *value;
}

bool BoolArgument(const flutter::EncodableValue* arguments, const char* key) {
  if (arguments == nullptr) return false;
  const auto* map = std::get_if<flutter::EncodableMap>(arguments);
  if (map == nullptr) return false;
  const auto entry = map->find(flutter::EncodableValue(key));
  if (entry == map->end()) return false;
  const auto* value = std::get_if<bool>(&entry->second);
  return value != nullptr && *value;
}

std::wstring TaskbarLabel(const flutter::EncodableValue* arguments,
                         const char* key) {
  const auto text = StringArgument(arguments, key);
  const int length = MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS,
                                       text.c_str(), -1, nullptr, 0);
  if (length <= 1) return {};
  std::wstring result(length, L'\0');
  MultiByteToWideChar(CP_UTF8, MB_ERR_INVALID_CHARS, text.c_str(), -1,
                     result.data(), length);
  result.pop_back();
  return result;
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  // Plugins and SetChildContent (especially SetFocus) can cause synchronous
  // WM_GETOBJECT requests. Once enabled, Flutter keeps semantics on.
  const HWND view = flutter_controller_->view()->GetNativeWindow();
  const BOOL gated =
      ::SetWindowSubclass(view, AccessibilityGate, kAccessibilityGateId, 0);
  LogAccessibility(gated ? L"gate installed before plugins and focus"
                         : L"gate not installed");

  RegisterPlugins(flutter_controller_->engine());
  dolby_media_players_ = std::make_unique<DolbyMediaPlayers>(
      flutter_controller_->engine()->messenger());
  audio_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "com.zarz.mornye/open_audio",
          &flutter::StandardMethodCodec::GetInstance());
  audio_channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        if (call.method_name() != "takePending") {
          result->NotImplemented();
          return;
        }
        audio_ready_ = true;
        result->Success(flutter::EncodableValue(pending_audio_));
        pending_audio_.clear();
      });
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "com.zarz.mornye/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) { HandleWindowCall(call, std::move(result)); });
  taskbar_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(), "com.zarz.mornye/taskbar",
          &flutter::StandardMethodCodec::GetInstance());
  taskbar_controls_ = std::make_unique<TaskbarControls>(
      GetHandle(), [this](const char* action) {
        taskbar_channel_->InvokeMethod(
            "button",
            std::make_unique<flutter::EncodableValue>(std::string(action)));
      });
  taskbar_channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        if (call.method_name() != "update") {
          result->NotImplemented();
          return;
        }
        const auto* args = call.arguments();
        TaskbarPlaybackState state;
        state.visible = BoolArgument(args, "visible");
        state.playing = BoolArgument(args, "playing");
        state.toggle = BoolArgument(args, "toggle");
        state.previous = BoolArgument(args, "previous");
        state.next = BoolArgument(args, "next");
        state.toggle_label = TaskbarLabel(args, "toggleLabel");
        state.previous_label = TaskbarLabel(args, "previousLabel");
        state.next_label = TaskbarLabel(args, "nextLabel");
        taskbar_controls_->Update(std::move(state));
        result->Success();
      });
  SetChildContent(view);
  LogAccessibility(L"SetChildContent returned");

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
    // The engine calls this once it has drawn the first frame, also when
    // that frame could not reach the window (surface not ready, or a size
    // change in between). An idle app draws nothing more, so the window
    // would stay blank: ask for a few more frames while it is visible.
    startup_redraws_left_ = kStartupRedraws;
    SetTimer(GetHandle(), kStartupRedrawTimer, kStartupRedrawIntervalMs,
             nullptr);
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OpenAudioFiles(const std::vector<std::string>& paths) {
  flutter::EncodableList files;
  for (const auto& path : paths) {
    // Keep protocol callbacks in app_links, and reject command-line flags.
    if (path.rfind("file:", 0) == 0 || path.rfind("\\\\", 0) == 0 ||
        (path.size() >= 3 && path[1] == ':' &&
         (path[2] == '\\' || path[2] == '/'))) {
      files.emplace_back(path);
    }
  }
  if (files.empty()) return;
  if (audio_ready_) {
    audio_channel_->InvokeMethod(
        "open", std::make_unique<flutter::EncodableValue>(files));
  } else {
    if (pending_audio_.size() >= 32) pending_audio_.erase(pending_audio_.begin());
    pending_audio_.emplace_back(files);
  }
}

void FlutterWindow::OnDestroy() {
  for (int id : hot_keys_) UnregisterHotKey(GetHandle(), id);
  hot_keys_.clear();
  dolby_media_players_ = nullptr;
  taskbar_controls_ = nullptr;
  taskbar_channel_ = nullptr;
  audio_channel_ = nullptr;
  window_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_HOTKEY && window_channel_ &&
      hot_keys_.count(static_cast<int>(wparam))) {
    window_channel_->InvokeMethod("hotKey", std::make_unique<flutter::EncodableValue>(
        static_cast<int>(wparam)));
    return 0;
  }
  if (message == WM_TIMER && wparam == kStartupRedrawTimer) {
    if (flutter_controller_) flutter_controller_->ForceRedraw();
    if (--startup_redraws_left_ <= 0) KillTimer(hwnd, kStartupRedrawTimer);
    return 0;
  }
  if (taskbar_controls_ && taskbar_controls_->HandleMessage(message, wparam)) {
    return 0;
  }
  if (message == WM_COPYDATA && lparam != 0) {
    const auto* data = reinterpret_cast<const COPYDATASTRUCT*>(lparam);
    if (data->dwData == kOpenAudioMessage) {
      if (data->lpData == nullptr || data->cbData < sizeof(wchar_t) ||
          data->cbData > 65536 || data->cbData % sizeof(wchar_t) != 0) {
        return FALSE;
      }
      const auto* text = static_cast<const wchar_t*>(data->lpData);
      const size_t length = data->cbData / sizeof(wchar_t);
      if (text[length - 1] != L'\0') return FALSE;
      int count = 0;
      auto** args = ::CommandLineToArgvW(text, &count);
      if (args == nullptr) return FALSE;
      std::vector<std::string> files;
      for (int i = 1; i < count; ++i) files.push_back(Utf8FromUtf16(args[i]));
      ::LocalFree(args);
      OpenAudioFiles(files);
      return TRUE;
    }
  }
  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_NCCALCSIZE:
      if (window_mode_ == "borderless" && !mini_player_ && wparam) {
        if (IsZoomed(hwnd)) {
          auto* size = reinterpret_cast<NCCALCSIZE_PARAMS*>(lparam);
          MONITORINFO monitor = {};
          monitor.cbSize = sizeof(monitor);
          if (GetMonitorInfo(
                  MonitorFromRect(&size->rgrc[0], MONITOR_DEFAULTTONEAREST),
                  &monitor)) {
            size->rgrc[0] = monitor.rcWork;
          }
        }
        return 0;
      }
      break;
    case WM_NCHITTEST:
      if (window_mode_ == "borderless" && !mini_player_ && !IsZoomed(hwnd)) {
        RECT bounds;
        GetWindowRect(hwnd, &bounds);
        const UINT dpi = GetDpiForWindow(hwnd);
        const int edge = MulDiv(8, dpi == 0 ? USER_DEFAULT_SCREEN_DPI : dpi,
                                USER_DEFAULT_SCREEN_DPI);
        const int x = GET_X_LPARAM(lparam);
        const int y = GET_Y_LPARAM(lparam);
        const bool left = x < bounds.left + edge;
        const bool right = x >= bounds.right - edge;
        const bool top = y < bounds.top + edge;
        const bool bottom = y >= bounds.bottom - edge;
        if (top && left) return HTTOPLEFT;
        if (top && right) return HTTOPRIGHT;
        if (bottom && left) return HTBOTTOMLEFT;
        if (bottom && right) return HTBOTTOMRIGHT;
        if (left) return HTLEFT;
        if (right) return HTRIGHT;
        if (top) return HTTOP;
        if (bottom) return HTBOTTOM;
      }
      break;
    case WM_DISPLAYCHANGE:
    case WM_DPICHANGED:
      if (window_mode_ == "fullscreen") {
        FitFullScreen();
        return 0;
      }
      break;
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
    case WM_DWMCOLORIZATIONCOLORCHANGED:
      // A system theme change would put the system's caption back.
      if (title_bar_color_) {
        ApplyTitleBarColor();
        return 0;
      }
      break;
    case WM_GETMINMAXINFO: {
      // The mini player is far smaller than the full layouts' minimum.
      if (mini_player_ || window_mode_ == "fullscreen") {
        break;
      }
      UINT dpi = GetDpiForWindow(hwnd);
      if (dpi == 0) {
        dpi = USER_DEFAULT_SCREEN_DPI;
      }
      RECT frame = {0, 0,
                    MulDiv(kMinimumClientWidth, dpi, USER_DEFAULT_SCREEN_DPI),
                    MulDiv(kMinimumClientHeight, dpi, USER_DEFAULT_SCREEN_DPI)};
      AdjustWindowRectExForDpi(
          &frame, static_cast<DWORD>(GetWindowLongPtr(hwnd, GWL_STYLE)), FALSE,
          static_cast<DWORD>(GetWindowLongPtr(hwnd, GWL_EXSTYLE)), dpi);
      auto* info = reinterpret_cast<MINMAXINFO*>(lparam);
      info->ptMinTrackSize.x = frame.right - frame.left;
      info->ptMinTrackSize.y = frame.bottom - frame.top;
      return 0;
    }
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}

void FlutterWindow::HandleWindowCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  if (method == "setHotKey") {
    const int id = static_cast<int>(NumberArgument(call.arguments(), "id", -1));
    const int scan = static_cast<int>(NumberArgument(call.arguments(), "code", -1));
    const UINT modifiers =
        static_cast<UINT>(NumberArgument(call.arguments(), "modifiers", 0));
    bool ok = id >= 0 && id < 0xC000;
    if (ok && hot_keys_.erase(id)) UnregisterHotKey(GetHandle(), id);
    if (ok && scan >= 0) {
      const UINT vk = MapVirtualKeyW(static_cast<UINT>(scan), MAPVK_VSC_TO_VK_EX);
      ok = vk != 0 && RegisterHotKey(GetHandle(), id, modifiers | MOD_NOREPEAT, vk);
      if (ok) hot_keys_.insert(id);
    }
    result->Success(flutter::EncodableValue(ok));
  } else if (method == "openMiniPlayer") {
    const double width = NumberArgument(call.arguments(), "width", 360);
    const double height = NumberArgument(call.arguments(), "height", 140);
    result->Success(flutter::EncodableValue(OpenMiniPlayer(width, height)));
  } else if (method == "closeMiniPlayer") {
    CloseMiniPlayer();
    result->Success();
  } else if (method == "startDrag") {
    // Answer first: the move loop runs until the mouse button is released.
    result->Success();
    StartDrag();
  } else if (method == "getWindowMode") {
    result->Success(flutter::EncodableValue(window_mode_));
  } else if (method == "isFullScreen") {
    result->Success(flutter::EncodableValue(window_mode_ == "fullscreen"));
  } else if (method == "setWindowMode") {
    result->Success(flutter::EncodableValue(
        SetWindowMode(StringArgument(call.arguments(), "mode"))));
  } else if (method == "minimizeWindow") {
    ShowWindow(GetHandle(), SW_MINIMIZE);
    result->Success();
  } else if (method == "zoomWindow" || method == "titleBarDoubleClick") {
    ZoomWindow();
    result->Success();
  } else if (method == "setTitleBarColor") {
    SetTitleBarColor(
        static_cast<int>(NumberArgument(call.arguments(), "color", 0)),
        BoolArgument(call.arguments(), "dark"));
    result->Success();
  } else if (method == "closeWindow") {
    result->Success();
    PostMessage(GetHandle(), WM_CLOSE, 0, 0);
  } else if (method == "startResize") {
    const bool from_left =
        StringArgument(call.arguments(), "edge") == "bottomLeft";
    result->Success();
    if (window_mode_ == "borderless" && !mini_player_ &&
        !IsZoomed(GetHandle())) {
      ReleaseCapture();
      SendMessage(GetHandle(), WM_SYSCOMMAND,
                  SC_SIZE | (from_left ? WMSZ_BOTTOMLEFT : WMSZ_BOTTOMRIGHT),
                  0);
    }
  } else {
    result->NotImplemented();
  }
}

bool FlutterWindow::OpenMiniPlayer(double width, double height) {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr || IsIconic(hwnd) || window_mode_ == "fullscreen") {
    return false;
  }
  UINT dpi = GetDpiForWindow(hwnd);
  if (dpi == 0) {
    dpi = USER_DEFAULT_SCREEN_DPI;
  }
  const int panel_width = MulDiv(static_cast<int>(std::lround(width)), dpi,
                                 USER_DEFAULT_SCREEN_DPI);
  const int panel_height = MulDiv(static_cast<int>(std::lround(height)), dpi,
                                  USER_DEFAULT_SCREEN_DPI);

  const bool opening = !mini_player_;
  if (opening) {
    mini_player_restore_placement_.length = sizeof(WINDOWPLACEMENT);
    GetWindowPlacement(hwnd, &mini_player_restore_placement_);
    mini_player_restore_style_ = GetWindowLongPtr(hwnd, GWL_STYLE);
    mini_player_ = true;
    if (IsZoomed(hwnd)) {
      ShowWindow(hwnd, SW_RESTORE);
    }
    // No caption or sizing border: the Flutter content moves the panel.
    SetWindowLongPtr(hwnd, GWL_STYLE,
                     mini_player_restore_style_ &
                         ~(WS_CAPTION | WS_THICKFRAME | WS_MAXIMIZEBOX |
                           WS_MAXIMIZE));
  }

  std::optional<POINT> origin;
  if (!opening) {
    RECT window_rect;
    GetWindowRect(hwnd, &window_rect);
    origin = POINT{window_rect.left, window_rect.top};
  } else {
    origin = mini_player_origin_;
  }

  // Keep the whole panel on the screen it opens on.
  HMONITOR monitor = origin
                         ? MonitorFromPoint(*origin, MONITOR_DEFAULTTONEAREST)
                         : MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST);
  MONITORINFO monitor_info = {};
  monitor_info.cbSize = sizeof(MONITORINFO);
  GetMonitorInfo(monitor, &monitor_info);
  const RECT& work = monitor_info.rcWork;
  if (!origin) {
    const int inset =
        MulDiv(kMiniPlayerScreenInset, dpi, USER_DEFAULT_SCREEN_DPI);
    origin = POINT{work.right - panel_width - inset, work.top + inset};
  }
  const LONG x = std::clamp<LONG>(
      origin->x, work.left, std::max<LONG>(work.left, work.right - panel_width));
  const LONG y = std::clamp<LONG>(
      origin->y, work.top, std::max<LONG>(work.top, work.bottom - panel_height));

  SetWindowPos(hwnd, HWND_TOPMOST, x, y, panel_width, panel_height,
               SWP_FRAMECHANGED | SWP_SHOWWINDOW);
  return true;
}

void FlutterWindow::CloseMiniPlayer() {
  if (!mini_player_) {
    return;
  }
  HWND hwnd = GetHandle();
  RECT window_rect;
  GetWindowRect(hwnd, &window_rect);
  mini_player_origin_ = POINT{window_rect.left, window_rect.top};
  mini_player_ = false;
  SetWindowLongPtr(hwnd, GWL_STYLE,
                   mini_player_restore_style_ & ~(WS_MAXIMIZE | WS_MINIMIZE));
  SetWindowPos(hwnd, HWND_NOTOPMOST, 0, 0, 0, 0,
               SWP_NOMOVE | SWP_NOSIZE | SWP_FRAMECHANGED);
  // Brings back the size and place, maximized when it was.
  SetWindowPlacement(hwnd, &mini_player_restore_placement_);
}

void FlutterWindow::StartDrag() {
  HWND hwnd = GetHandle();
  if (hwnd == nullptr || window_mode_ == "fullscreen") {
    return;
  }
  // The Flutter view holds the mouse capture from the button press; hand
  // the drag to the system move loop, as a title bar would.
  ReleaseCapture();
  SendMessage(hwnd, WM_SYSCOMMAND, SC_MOVE | HTCAPTION, 0);
}

void FlutterWindow::NotifyWindowMode() {
  if (window_channel_) {
    window_channel_->InvokeMethod(
        "windowModeChanged",
        std::make_unique<flutter::EncodableValue>(window_mode_));
  }
}

void FlutterWindow::FitFullScreen() {
  const HWND hwnd = GetHandle();
  MONITORINFO monitor = {};
  monitor.cbSize = sizeof(monitor);
  if (!GetMonitorInfo(MonitorFromWindow(hwnd, MONITOR_DEFAULTTONEAREST),
                      &monitor))
    return;
  const RECT& bounds = monitor.rcMonitor;
  SetWindowPos(hwnd, HWND_TOP, bounds.left, bounds.top,
               bounds.right - bounds.left, bounds.bottom - bounds.top,
               SWP_FRAMECHANGED | SWP_NOOWNERZORDER);
}

bool FlutterWindow::SetWindowMode(const std::string& mode) {
  const HWND hwnd = GetHandle();
  if (hwnd == nullptr || mini_player_ ||
      (mode != "windowed" && mode != "fullscreen" && mode != "borderless")) {
    return false;
  }
  if (mode == window_mode_) {
    NotifyWindowMode();
    return true;
  }
  const bool was_fullscreen = window_mode_ == "fullscreen";
  if (window_mode_ == "windowed") {
    windowed_style_ =
        GetWindowLongPtr(hwnd, GWL_STYLE) & ~(WS_MAXIMIZE | WS_MINIMIZE);
    windowed_ex_style_ = GetWindowLongPtr(hwnd, GWL_EXSTYLE);
  }
  if (mode == "fullscreen") {
    fullscreen_restore_placement_.length = sizeof(WINDOWPLACEMENT);
    GetWindowPlacement(hwnd, &fullscreen_restore_placement_);
    if (IsZoomed(hwnd) || IsIconic(hwnd)) ShowWindow(hwnd, SW_RESTORE);
  }
  const bool maximized = IsZoomed(hwnd);
  window_mode_ = mode;
  LONG_PTR style = windowed_style_;
  LONG_PTR ex_style = windowed_ex_style_;
  if (mode == "fullscreen") {
    style &= ~WS_OVERLAPPEDWINDOW;
  } else if (mode == "borderless") {
    style &= ~WS_CAPTION;
  }
  if (maximized && mode != "fullscreen") style |= WS_MAXIMIZE;
  if (mode != "windowed") {
    ex_style &= ~(WS_EX_DLGMODALFRAME | WS_EX_WINDOWEDGE | WS_EX_CLIENTEDGE |
                  WS_EX_STATICEDGE);
  }
  SetWindowLongPtr(hwnd, GWL_STYLE, style);
  SetWindowLongPtr(hwnd, GWL_EXSTYLE, ex_style);
  if (mode == "fullscreen") {
    FitFullScreen();
  } else {
    SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_FRAMECHANGED);
    if (was_fullscreen)
      SetWindowPlacement(hwnd, &fullscreen_restore_placement_);
  }
  NotifyWindowMode();
  return true;
}

void FlutterWindow::ZoomWindow() {
  if (window_mode_ != "fullscreen" && !mini_player_) {
    ShowWindow(GetHandle(), IsZoomed(GetHandle()) ? SW_RESTORE : SW_MAXIMIZE);
  }
}

void FlutterWindow::SetTitleBarColor(int rgb, bool dark) {
  const bool repaint = !title_bar_color_ || title_bar_dark_ != dark;
  title_bar_color_ = RGB((rgb >> 16) & 0xFF, (rgb >> 8) & 0xFF, rgb & 0xFF);
  title_bar_dark_ = dark;
  ApplyTitleBarColor();
  // Windows 10 repaints its caption only when the frame changes.
  if (repaint && GetHandle() != nullptr) {
    SetWindowPos(GetHandle(), nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE |
                     SWP_FRAMECHANGED);
  }
}

void FlutterWindow::ApplyTitleBarColor() {
  const HWND hwnd = GetHandle();
  if (hwnd == nullptr || !title_bar_color_) {
    return;
  }
  const BOOL dark = title_bar_dark_ ? TRUE : FALSE;
  const COLORREF color = *title_bar_color_;
  DwmSetWindowAttribute(hwnd, kDwmUseImmersiveDarkMode, &dark, sizeof(dark));
  DwmSetWindowAttribute(hwnd, kDwmCaptionColor, &color, sizeof(color));
  DwmSetWindowAttribute(hwnd, kDwmBorderColor, &color, sizeof(color));
}
