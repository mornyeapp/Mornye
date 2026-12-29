#include "flutter_window.h"

#include <commctrl.h>
#include <dwmapi.h>
#include <flutter/method_result_functions.h>
#include <flutter/standard_method_codec.h>
#include <flutter_windows.h>
#include <shellapi.h>
#include <tlhelp32.h>
#include <windowsx.h>

#include <algorithm>
#include <cmath>
#include <cstdio>
#include <map>
#include <optional>
#include <string>
#include <variant>

#include "app_actions.h"
#include "flutter/generated_plugin_registrant.h"
#include "resource.h"
#include "utils.h"

namespace {

// Smallest client area, in logical pixels, that the desktop layouts support:
// a phone's width, and the height of the player alone.
constexpr int kMinimumClientWidth = 360;
constexpr int kMinimumClientHeight = 180;

// Gap, in logical pixels, between a new mini player and the screen corner.
constexpr int kMiniPlayerScreenInset = 16;

// Frames asked for after the window first shows, and the time between them.
constexpr UINT_PTR kStartupRedrawTimer = 0x4D52;
constexpr UINT kStartupRedrawIntervalMs = 250;
constexpr int kStartupRedraws = 8;
constexpr UINT kTrayMessage = WM_APP + 0x0D49;
constexpr UINT kTrayOpenMessage = WM_APP + 0x0D4A;

// The tray menu opens without its card when the app takes longer to draw it.
constexpr UINT_PTR kTrayCardTimer = 0x4D54;
constexpr UINT kTrayCardPatienceMs = 400;
constexpr int kTrayCardCommand = 100;
const UINT kTaskbarCreated = RegisterWindowMessageW(L"TaskbarCreated");

constexpr wchar_t kSettingsKey[] = L"Software\\Mornye";
constexpr wchar_t kPlacementValue[] = L"WindowPlacement";

// The window as kept between launches, in physical pixels.
struct SavedPlacement {
  RECT bounds;
  DWORD maximized;
};

// Whether enough of the title bar of |bounds| lies on a connected screen to
// move the window by it.
bool TitleBarReachable(const RECT& bounds) {
  const RECT bar = {bounds.left, bounds.top, bounds.right, bounds.top + 40};
  const HMONITOR monitor = MonitorFromRect(&bar, MONITOR_DEFAULTTONULL);
  MONITORINFO info = {};
  info.cbSize = sizeof(info);
  RECT shown = {};
  return monitor != nullptr && GetMonitorInfo(monitor, &info) &&
         IntersectRect(&shown, &bar, &info.rcWork) &&
         shown.right - shown.left >= 160 && shown.bottom - shown.top >= 20;
}

void RestoreTrayWindow(HWND window) {
  ShowWindow(window, IsIconic(window) ? SW_RESTORE : SW_SHOW);
  SetForegroundWindow(window);
}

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

constexpr UINT_PTR kFrameHitsId = 0x4D46;

// Has Windows work the frame out again, at the same size and place.
void RefreshFrame(HWND hwnd) {
  ::SetWindowPos(hwnd, nullptr, 0, 0, 0, 0,
                 SWP_NOMOVE | SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE |
                     SWP_FRAMECHANGED);
}

UINT WindowDpi(HWND hwnd) {
  const UINT dpi = ::GetDpiForWindow(hwnd);
  return dpi == 0 ? USER_DEFAULT_SCREEN_DPI : dpi;
}

// Height of the edge that resizes a window, also how far a maximized one
// hangs over the screen.
int ResizeEdge(UINT dpi) {
  return ::GetSystemMetricsForDpi(SM_CYSIZEFRAME, dpi) +
         ::GetSystemMetricsForDpi(SM_CXPADDEDBORDER, dpi);
}

// The edges of the screen under |window| that hide a taskbar.
window_frame::HiddenBars HiddenBars(const RECT& window) {
  window_frame::HiddenBars bars;
  MONITORINFO monitor = {};
  monitor.cbSize = sizeof(monitor);
  if (!::GetMonitorInfo(::MonitorFromRect(&window, MONITOR_DEFAULTTONEAREST),
                        &monitor)) {
    return bars;
  }
  const auto hides = [&monitor](UINT edge) {
    APPBARDATA data = {};
    data.cbSize = sizeof(data);
    data.uEdge = edge;
    data.rc = monitor.rcMonitor;
    return ::SHAppBarMessage(ABM_GETAUTOHIDEBAREX, &data) != 0;
  };
  bars.left = hides(ABE_LEFT);
  bars.top = hides(ABE_TOP);
  bars.right = hides(ABE_RIGHT);
  bars.bottom = hides(ABE_BOTTOM);
  return bars;
}

window_frame::Rect FrameRect(const RECT& rect) {
  return {rect.left, rect.top, rect.right, rect.bottom};
}

bool IsWindowButton(LRESULT hit) {
  return hit == HTMINBUTTON || hit == HTMAXBUTTON || hit == HTCLOSE;
}

// The button's name in Dart, null for none.
flutter::EncodableValue WindowButtonName(LRESULT hit) {
  switch (hit) {
    case HTMINBUTTON:
      return flutter::EncodableValue("minimize");
    case HTMAXBUTTON:
      return flutter::EncodableValue("maximize");
    case HTCLOSE:
      return flutter::EncodableValue("close");
    default:
      return flutter::EncodableValue();
  }
}

// The button colors of a contrast theme, null without one.
flutter::EncodableValue ContrastColors() {
  HIGHCONTRASTW contrast = {};
  contrast.cbSize = sizeof(contrast);
  if (!::SystemParametersInfoW(SPI_GETHIGHCONTRAST, sizeof(contrast),
                               &contrast, 0) ||
      (contrast.dwFlags & HCF_HIGHCONTRASTON) == 0) {
    return flutter::EncodableValue();
  }
  flutter::EncodableList colors;
  for (const int index :
       {COLOR_BTNFACE, COLOR_BTNTEXT, COLOR_HIGHLIGHT, COLOR_HIGHLIGHTTEXT}) {
    const COLORREF color = ::GetSysColor(index);
    colors.emplace_back(static_cast<int32_t>(
        (GetRValue(color) << 16) | (GetGValue(color) << 8) | GetBValue(color)));
  }
  return flutter::EncodableValue(colors);
}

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

  // Before the view exists, so it starts at the size it keeps. Only Windows
  // 11 takes a border color, and it brought the window layouts too.
  const COLORREF default_border = 0xFFFFFFFF;
  snap_layouts_ = SUCCEEDED(DwmSetWindowAttribute(
      GetHandle(), kDwmBorderColor, &default_border, sizeof(default_border)));
  page_frame_ = true;
  RefreshFrame(GetHandle());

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
  if (!::SetWindowSubclass(view, PassFrameHits, kFrameHitsId,
                           reinterpret_cast<DWORD_PTR>(this))) {
    // Without it nothing could click the buttons: keep the title bar.
    page_frame_ = false;
    RefreshFrame(GetHandle());
  }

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
  app_action_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.zarz.mornye/app_actions",
          &flutter::StandardMethodCodec::GetInstance());
  app_action_channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        if (call.method_name() == "ready") {
          result->Success();
          app_actions_ready_ = true;
          const std::string pending = std::move(pending_app_action_);
          pending_app_action_.clear();
          if (!pending.empty()) RunAppAction(pending);
        } else if (call.method_name() == "titles") {
          result->Success();
          std::map<std::string, std::wstring> titles;
          const auto* map =
              std::get_if<flutter::EncodableMap>(call.arguments());
          if (map == nullptr) return;
          for (const auto& entry : *map) {
            const auto* id = std::get_if<std::string>(&entry.first);
            if (id == nullptr) continue;
            titles[*id] = TaskbarLabel(call.arguments(), id->c_str());
          }
          PublishJumpList(titles);
        } else {
          result->NotImplemented();
        }
      });
  // Asked for by name, as a computer with modern standby may not tell of
  // its sleep otherwise.
  sleep_notice_ = RegisterSuspendResumeNotification(
      GetHandle(), DEVICE_NOTIFY_WINDOW_HANDLE);
  SetChildContent(view);
  LogAccessibility(L"SetChildContent returned");

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    if (start_maximized_) {
      ShowWindow(GetHandle(), SW_SHOWMAXIMIZED);
    } else {
      this->Show();
    }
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

void FlutterWindow::RunAppAction(const std::string& action) {
  if (!IsAppAction(action)) return;
  if (!app_actions_ready_ || !app_action_channel_) {
    // The window is about to show itself.
    pending_app_action_ = action;
    return;
  }
  if (AppActionOpensPage(action)) RestoreTrayWindow(GetHandle());
  app_action_channel_->InvokeMethod(
      "run", std::make_unique<flutter::EncodableValue>(action),
      std::make_unique<flutter::MethodResultFunctions<flutter::EncodableValue>>(
          [this](const flutter::EncodableValue* ran) {
            // Nothing to play: the page that opened instead says so.
            const auto* played = std::get_if<bool>(ran);
            if (played != nullptr && !*played && GetHandle() != nullptr) {
              RestoreTrayWindow(GetHandle());
            }
          },
          nullptr, nullptr));
}

void FlutterWindow::OnDestroy() {
  for (int id : hot_keys_) UnregisterHotKey(GetHandle(), id);
  hot_keys_.clear();
  if (sleep_notice_ != nullptr) {
    UnregisterSuspendResumeNotification(sleep_notice_);
    sleep_notice_ = nullptr;
  }
  dolby_media_players_ = nullptr;
  taskbar_controls_ = nullptr;
  taskbar_channel_ = nullptr;
  app_action_channel_ = nullptr;
  audio_channel_ = nullptr;
  window_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::AddTrayIcon(HWND window) {
  NOTIFYICONDATAW icon = {};
  icon.cbSize = sizeof(icon);
  icon.hWnd = window;
  icon.uID = 1;
  icon.uFlags = NIF_ICON | NIF_MESSAGE | NIF_TIP;
  icon.uCallbackMessage = kTrayMessage;
  icon.hIcon =
      LoadIconW(GetModuleHandleW(nullptr), MAKEINTRESOURCEW(IDI_APP_ICON));
  wcscpy_s(icon.szTip, L"Mornye");
  tray_visible_ = Shell_NotifyIconW(NIM_ADD, &icon) != FALSE;
}

void FlutterWindow::RemoveTrayIcon(HWND window) {
  if (!tray_visible_) return;
  NOTIFYICONDATAW icon = {};
  icon.cbSize = sizeof(icon);
  icon.hWnd = window;
  icon.uID = 1;
  Shell_NotifyIconW(NIM_DELETE, &icon);
  tray_visible_ = false;
}

void FlutterWindow::OpenTrayMenu(HWND window) {
  // The icon hands over the foreground now, not when the card arrives.
  SetForegroundWindow(window);
  GetCursorPos(&tray_point_);
  tray_card_.reset();
  if (!window_channel_ || !ContrastColors().IsNull() ||
      RunningScreenReader() != nullptr) {
    ShowTrayMenu(window);
    return;
  }
  const int request = ++tray_request_;
  const HMONITOR monitor =
      MonitorFromPoint(tray_point_, MONITOR_DEFAULTTONEAREST);
  tray_dpi_ = FlutterDesktopGetDpiForMonitor(monitor);
  const double scale = tray_dpi_ / 96.0;
  // The menu runs a loop of its own until it closes, so it opens from a
  // message and not inside the answer.
  const auto open = [this, window, request, scale](
                        const flutter::EncodableValue* answer) {
    if (request != tray_request_) return;
    tray_card_ = TrayCard::From(answer, scale);
    PostMessageW(window, kTrayOpenMessage, static_cast<WPARAM>(request), 0);
  };
  SetTimer(window, kTrayCardTimer, kTrayCardPatienceMs, nullptr);
  window_channel_->InvokeMethod(
      "trayCard", std::make_unique<flutter::EncodableValue>(scale),
      std::make_unique<flutter::MethodResultFunctions<flutter::EncodableValue>>(
          open,
          [open](const std::string&, const std::string&,
                 const flutter::EncodableValue*) { open(nullptr); },
          [open]() { open(nullptr); }));
}

void FlutterWindow::ShowTrayMenu(HWND window) {
  // Answers still on their way are for a menu that has opened.
  ++tray_request_;
  KillTimer(window, kTrayCardTimer);
  if (!tray_menu_) return;
  HMENU menu = CreatePopupMenu();
  if (!menu) return;
  static constexpr const char* keys[] = {
      "show",      "title",     "previous", "playPause", "next",
      "stop",      "downloads", "recognize", "quit"};
  if (tray_card_) {
    AppendMenuW(menu, MF_OWNERDRAW, kTrayCardCommand, nullptr);
  }
  for (size_t i = 0; i < ARRAYSIZE(keys); ++i) {
    const std::string key = keys[i];
    if (tray_card_ &&
        (key == "title" || key == "previous" || key == "playPause" ||
         key == "next" || tray_card_->Has(key))) {
      continue;
    }
    auto label = TaskbarLabel(&*tray_menu_, keys[i]);
    if (label.empty()) continue;
    // Track names and translations may contain literal ampersands.
    for (auto pos = label.find(L'&'); pos != std::wstring::npos;
         pos = label.find(L'&', pos + 2)) {
      label.insert(pos, 1, L'&');
    }
    if (!tray_card_ &&
        (key == "title" || key == "downloads" || key == "quit")) {
      AppendMenuW(menu, MF_SEPARATOR, 0, nullptr);
    }
    AppendMenuW(menu, key == "title" ? MF_GRAYED : MF_STRING, i + 1,
                label.c_str());
  }
  const int command = TrackPopupMenu(
      menu, TPM_RETURNCMD | TPM_NONOTIFY | TPM_RIGHTBUTTON, tray_point_.x,
      tray_point_.y, 0, window, nullptr);
  POINT pressed = {};
  GetCursorPos(&pressed);
  DestroyMenu(menu);
  PostMessageW(window, WM_NULL, 0, 0);
  std::string action;
  if (command == kTrayCardCommand && tray_card_) {
    action = tray_card_->ActionAt(pressed);
  } else if (command > 0 && static_cast<size_t>(command) <= ARRAYSIZE(keys)) {
    action = keys[command - 1];
  }
  tray_card_.reset();
  if (action.empty()) return;
  if (action == "quit") {
    tray_quitting_ = true;
    PostMessageW(window, WM_CLOSE, 0, 0);
    return;
  }
  if (action == "show" || action == "downloads" || action == "recognize") {
    RestoreTrayWindow(window);
  }
  if (action != "show" && window_channel_) {
    window_channel_->InvokeMethod(
        "trayAction", std::make_unique<flutter::EncodableValue>(action));
  }
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_CLOSE || message == WM_EXITSIZEMOVE ||
      (message == WM_ENDSESSION && wparam)) {
    SavePlacement();
  }
  if (message == WM_CLOSE && !tray_quitting_ && tray_menu_ &&
      BoolArgument(&*tray_menu_, "hide")) {
    ShowWindow(hwnd, tray_visible_ ? SW_HIDE : SW_MINIMIZE);
    return 0;
  }
  if (message == WM_DESTROY) RemoveTrayIcon(hwnd);
  if (kTaskbarCreated && message == kTaskbarCreated && tray_menu_) {
    // Explorer lost the notification icons. Never leave a window unreachable.
    AddTrayIcon(hwnd);
    if (!tray_visible_ && !IsWindowVisible(hwnd)) RestoreTrayWindow(hwnd);
  }
  if (message == kTrayMessage && tray_menu_) {
    if (lparam == WM_LBUTTONUP) RestoreTrayWindow(hwnd);
    if (lparam == WM_RBUTTONUP) OpenTrayMenu(hwnd);
    return 0;
  }
  if (message == kTrayOpenMessage) {
    if (static_cast<int>(wparam) == tray_request_) ShowTrayMenu(hwnd);
    return 0;
  }
  if (message == WM_TIMER && wparam == kTrayCardTimer) {
    ShowTrayMenu(hwnd);
    return 0;
  }
  if (message == WM_MEASUREITEM && wparam == 0 && tray_card_) {
    tray_card_->Measure(reinterpret_cast<MEASUREITEMSTRUCT*>(lparam),
                        tray_dpi_);
    return TRUE;
  }
  if (message == WM_DRAWITEM && wparam == 0 && tray_card_) {
    tray_card_->Draw(*reinterpret_cast<const DRAWITEMSTRUCT*>(lparam));
    return TRUE;
  }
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
    if (data->dwData == kAppActionMessage) {
      if (data->lpData == nullptr || data->cbData > 32) return FALSE;
      const std::string action(static_cast<const char*>(data->lpData),
                               data->cbData);
      if (!IsAppAction(action)) return FALSE;
      RunAppAction(action);
      return TRUE;
    }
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
      if (HasPageFrame() && !IsIconic(hwnd)) {
        // The first rectangle of either form of the message: the window's
        // on the way in, the client area's on the way out.
        auto* rect = reinterpret_cast<RECT*>(lparam);
        const RECT bounds = *rect;
        const LRESULT result = DefWindowProc(hwnd, message, wparam, lparam);
        const bool maximized = IsZoomed(hwnd) != FALSE;
        const auto client = window_frame::ClientArea(
            FrameRect(bounds), FrameRect(*rect), maximized,
            ResizeEdge(WindowDpi(hwnd)),
            maximized ? HiddenBars(bounds) : window_frame::HiddenBars());
        *rect = {client.left, client.top, client.right, client.bottom};
        return result;
      }
      break;
    case WM_NCMOUSEMOVE:
    case WM_NCMOUSELEAVE:
    case WM_NCLBUTTONDOWN:
    case WM_NCLBUTTONDBLCLK:
    case WM_NCLBUTTONUP:
      if (HasPageFrame() && HandleWindowButtonMouse(message, wparam)) return 0;
      break;
    case WM_SIZE:
      if (wparam != SIZE_MINIMIZED &&
          maximized_ != (wparam == SIZE_MAXIMIZED)) {
        maximized_ = wparam == SIZE_MAXIMIZED;
        NotifyWindowFrame();
      }
      break;
    case WM_SETTINGCHANGE:
    case WM_SYSCOLORCHANGE:
      // A contrast theme brings its own button colors.
      if (message == WM_SYSCOLORCHANGE || wparam == SPI_SETHIGHCONTRAST) {
        NotifyWindowFrame();
      }
      break;
    case WM_NCHITTEST:
      if (HasPageFrame()) {
        // The side and bottom edges are still the system's.
        const LRESULT hit = DefWindowProc(hwnd, message, wparam, lparam);
        if (hit != HTCLIENT) return hit;
        return PageFrameHitTest({GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)});
      }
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
      if (message == WM_DPICHANGED && HasPageFrame()) {
        // The edges scale too, also when the size stays the same.
        const LRESULT result =
            Win32Window::MessageHandler(hwnd, message, wparam, lparam);
        RefreshFrame(hwnd);
        return result;
      }
      break;
    case WM_POWERBROADCAST:
      // The page can pause the song first (lib/services/desktop_sleep.dart).
      // A second notice of the same sleep changes nothing.
      if (wparam == PBT_APMSUSPEND && window_channel_) {
        window_channel_->InvokeMethod("systemSleep", nullptr);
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
      // The page itself reaches the top edge.
      if (HasPageFrame()) frame.top = 0;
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
  if (method == "setTrayMenu") {
    if (TaskbarLabel(call.arguments(), "show").empty()) {
      if (tray_menu_ && !IsWindowVisible(GetHandle())) {
        RestoreTrayWindow(GetHandle());
      }
      tray_menu_.reset();
      RemoveTrayIcon(GetHandle());
    } else {
      tray_menu_ = *call.arguments();
      if (!tray_visible_) AddTrayIcon(GetHandle());
    }
    result->Success();
  } else if (method == "setHotKey") {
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
  } else if (method == "setHolidayIcon") {
    const auto* on = std::get_if<bool>(call.arguments());
    SetHolidayIcon(on != nullptr && *on);
    result->Success();
  } else if (method == "setDownloadProgress") {
    const std::string state = StringArgument(call.arguments(), "state");
    if (taskbar_controls_) {
      taskbar_controls_->SetProgress(
          state == "running"   ? TBPF_NORMAL
          : state == "paused"  ? TBPF_PAUSED
          : state == "failing" ? TBPF_ERROR
                               : TBPF_NOPROGRESS,
          static_cast<int>(NumberArgument(call.arguments(), "percent", 0)));
    }
    result->Success();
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
  } else if (method == "conservePower") {
    SYSTEM_POWER_STATUS power{};
    result->Success(flutter::EncodableValue(
        !GetSystemPowerStatus(&power) || power.SystemStatusFlag == 1));
  } else if (method == "setWindowMode") {
    result->Success(flutter::EncodableValue(
        SetWindowMode(StringArgument(call.arguments(), "mode"))));
  } else if (method == "showWindow") {
    RestoreTrayWindow(GetHandle());
    result->Success();
  } else if (method == "minimizeWindow") {
    ShowWindow(GetHandle(), SW_MINIMIZE);
    result->Success();
  } else if (method == "zoomWindow" || method == "titleBarDoubleClick") {
    ZoomWindow();
    result->Success();
  } else if (method == "getWindowFrame") {
    result->Success(WindowFrame());
  } else if (method == "setWindowButtons") {
    window_buttons_.width =
        NumberArgument(call.arguments(), "width", window_buttons_.width);
    window_buttons_.height =
        NumberArgument(call.arguments(), "height", window_buttons_.height);
    result->Success();
  } else if (method == "showSystemMenu") {
    // Answer first: the menu runs its own loop until it closes.
    result->Success();
    ShowSystemMenu();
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
    SetWindowButtonState(HTNOWHERE, HTNOWHERE);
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

void FlutterWindow::SavePlacement() {
  WINDOWPLACEMENT placement = {};
  placement.length = sizeof(placement);
  if (mini_player_) {
    placement = mini_player_restore_placement_;
  } else if (window_mode_ == "fullscreen") {
    placement = fullscreen_restore_placement_;
  } else if (!GetWindowPlacement(GetHandle(), &placement)) {
    return;
  }
  const bool maximized =
      placement.showCmd == SW_SHOWMAXIMIZED ||
      (placement.showCmd == SW_SHOWMINIMIZED &&
       (placement.flags & WPF_RESTORETOMAXIMIZED) != 0);
  const SavedPlacement saved = {placement.rcNormalPosition,
                                maximized ? 1ul : 0ul};
  RegSetKeyValueW(HKEY_CURRENT_USER, kSettingsKey, kPlacementValue, REG_BINARY,
                  &saved, sizeof(saved));
}

void FlutterWindow::RestorePlacement() {
  SavedPlacement saved = {};
  DWORD size = sizeof(saved);
  if (RegGetValueW(HKEY_CURRENT_USER, kSettingsKey, kPlacementValue,
                   RRF_RT_REG_BINARY, nullptr, &saved,
                   &size) != ERROR_SUCCESS ||
      size != sizeof(saved) ||
      saved.bounds.right - saved.bounds.left < kMinimumClientWidth ||
      saved.bounds.bottom - saved.bounds.top < kMinimumClientHeight ||
      !TitleBarReachable(saved.bounds)) {
    return;
  }
  WINDOWPLACEMENT placement = {};
  placement.length = sizeof(placement);
  placement.showCmd = SW_HIDE;
  placement.rcNormalPosition = saved.bounds;
  // Moving to a screen with another scale resizes the window once; the
  // second call sets the size kept.
  SetWindowPlacement(GetHandle(), &placement);
  SetWindowPlacement(GetHandle(), &placement);
  start_maximized_ = saved.maximized != 0;
}

void FlutterWindow::SetHolidayIcon(bool on) {
  // Without an icon of its own the window shows the class icon, the usual one.
  const auto set = [this, on](WPARAM kind, int metric) {
    const int size = GetSystemMetrics(metric);
    HANDLE icon = on ? LoadImage(GetModuleHandle(nullptr),
                                 MAKEINTRESOURCE(IDI_HOLIDAY_ICON), IMAGE_ICON,
                                 size, size, LR_SHARED)
                     : nullptr;
    SendMessage(GetHandle(), WM_SETICON, kind, reinterpret_cast<LPARAM>(icon));
  };
  set(ICON_BIG, SM_CXICON);
  set(ICON_SMALL, SM_CXSMICON);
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
  SetWindowButtonState(HTNOWHERE, HTNOWHERE);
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
  NotifyWindowFrame();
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
  if (repaint && GetHandle() != nullptr) RefreshFrame(GetHandle());
}

bool FlutterWindow::HasPageFrame() const {
  return page_frame_ && window_mode_ == "windowed" && !mini_player_;
}

LRESULT FlutterWindow::PageFrameHitTest(POINT screen) {
  const HWND hwnd = GetHandle();
  RECT client;
  if (hwnd == nullptr || !GetClientRect(hwnd, &client) ||
      !ScreenToClient(hwnd, &screen)) {
    return HTCLIENT;
  }
  const UINT dpi = WindowDpi(hwnd);
  const auto part = window_frame::PartAt(
      screen.x, screen.y, client.right,
      static_cast<double>(dpi) / USER_DEFAULT_SCREEN_DPI, window_buttons_,
      IsZoomed(hwnd) ? 0 : ResizeEdge(dpi));
  switch (part) {
    case window_frame::Part::kMinimize:
      return HTMINBUTTON;
    case window_frame::Part::kMaximize:
      return HTMAXBUTTON;
    case window_frame::Part::kClose:
      return HTCLOSE;
    case window_frame::Part::kTop:
      return HTTOP;
    case window_frame::Part::kTopLeft:
      return HTTOPLEFT;
    case window_frame::Part::kPage:
      break;
  }
  return HTCLIENT;
}

bool FlutterWindow::HandleWindowButtonMouse(UINT message, WPARAM hit) {
  const HWND hwnd = GetHandle();
  if (message == WM_NCMOUSELEAVE) {
    SetWindowButtonState(HTNOWHERE, pressed_button_);
    return false;
  }
  const LRESULT button = IsWindowButton(static_cast<LRESULT>(hit))
                             ? static_cast<LRESULT>(hit)
                             : HTNOWHERE;
  LRESULT pressed = pressed_button_;
  bool clicked = false;
  if (message == WM_NCMOUSEMOVE) {
    if (button != HTNOWHERE && hovered_button_ == HTNOWHERE) {
      TRACKMOUSEEVENT track = {};
      track.cbSize = sizeof(track);
      track.dwFlags = TME_LEAVE | TME_NONCLIENT;
      track.hwndTrack = hwnd;
      TrackMouseEvent(&track);
    }
    // The button came up elsewhere.
    if (GetKeyState(VK_LBUTTON) >= 0) pressed = HTNOWHERE;
  } else if (message == WM_NCLBUTTONUP) {
    clicked = button != HTNOWHERE && button == pressed;
    pressed = HTNOWHERE;
  } else {
    pressed = button;
  }
  // While one button is held, the others do not light up.
  const bool lit = !clicked && (pressed == HTNOWHERE || pressed == button);
  SetWindowButtonState(lit ? button : HTNOWHERE, pressed);
  if (clicked) {
    if (button == HTMINBUTTON) {
      ShowWindow(hwnd, SW_MINIMIZE);
    } else if (button == HTMAXBUTTON) {
      ZoomWindow();
    } else {
      PostMessage(hwnd, WM_CLOSE, 0, 0);
    }
  }
  // Windows would draw and track its own buttons on a press it gets.
  return button != HTNOWHERE;
}

void FlutterWindow::SetWindowButtonState(LRESULT hovered, LRESULT pressed) {
  if (hovered == hovered_button_ && pressed == pressed_button_) return;
  hovered_button_ = hovered;
  pressed_button_ = pressed;
  if (!window_channel_) return;
  // A press shows only while the pointer is on its button.
  window_channel_->InvokeMethod(
      "windowButtonsChanged",
      std::make_unique<flutter::EncodableValue>(flutter::EncodableMap{
          {flutter::EncodableValue("hovered"), WindowButtonName(hovered)},
          {flutter::EncodableValue("pressed"),
           WindowButtonName(pressed == hovered ? pressed : HTNOWHERE)},
      }));
}

flutter::EncodableValue FlutterWindow::WindowFrame() const {
  return flutter::EncodableValue(flutter::EncodableMap{
      {flutter::EncodableValue("ownTitleBar"),
       flutter::EncodableValue(page_frame_ && window_mode_ == "windowed")},
      {flutter::EncodableValue("maximized"),
       flutter::EncodableValue(maximized_)},
      {flutter::EncodableValue("snapLayouts"),
       flutter::EncodableValue(snap_layouts_)},
      {flutter::EncodableValue("contrast"), ContrastColors()},
  });
}

void FlutterWindow::NotifyWindowFrame() {
  if (window_channel_) {
    window_channel_->InvokeMethod(
        "windowFrameChanged",
        std::make_unique<flutter::EncodableValue>(WindowFrame()));
  }
}

void FlutterWindow::ShowSystemMenu() {
  const HWND hwnd = GetHandle();
  if (hwnd == nullptr || !HasPageFrame()) return;
  const HMENU menu = GetSystemMenu(hwnd, FALSE);
  POINT at;
  if (menu == nullptr || !GetCursorPos(&at)) return;
  // The system sets these only when it opens the menu itself.
  const bool maximized = IsZoomed(hwnd) != FALSE;
  const auto enable = [menu](UINT item, bool enabled) {
    EnableMenuItem(menu, item,
                   MF_BYCOMMAND | (enabled ? MF_ENABLED : MF_GRAYED));
  };
  enable(SC_RESTORE, maximized);
  enable(SC_MOVE, !maximized);
  enable(SC_SIZE, !maximized);
  enable(SC_MINIMIZE, true);
  enable(SC_MAXIMIZE, !maximized);
  ReleaseCapture();
  const UINT align = GetSystemMetrics(SM_MENUDROPALIGNMENT) != 0
                         ? TPM_RIGHTALIGN
                         : TPM_LEFTALIGN;
  const auto command = static_cast<WPARAM>(TrackPopupMenu(
      menu, TPM_RETURNCMD | align, at.x, at.y, 0, hwnd, nullptr));
  if (command != 0) PostMessage(hwnd, WM_SYSCOMMAND, command, 0);
}

LRESULT CALLBACK FlutterWindow::PassFrameHits(HWND view, UINT message,
                                              WPARAM wparam, LPARAM lparam,
                                              UINT_PTR id, DWORD_PTR window) {
  auto* self = reinterpret_cast<FlutterWindow*>(window);
  if (message == WM_NCHITTEST) {
    if (self->HasPageFrame() &&
        self->PageFrameHitTest({GET_X_LPARAM(lparam), GET_Y_LPARAM(lparam)}) !=
            HTCLIENT) {
      return HTTRANSPARENT;
    }
  } else if (message == WM_NCDESTROY) {
    ::RemoveWindowSubclass(view, PassFrameHits, id);
  }
  return ::DefSubclassProc(view, message, wparam, lparam);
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
