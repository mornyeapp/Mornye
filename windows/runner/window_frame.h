#ifndef RUNNER_WINDOW_FRAME_H_
#define RUNNER_WINDOW_FRAME_H_

// The geometry of the windowed frame without a title bar, in physical
// pixels. No Windows types, so it compiles and runs anywhere.
namespace window_frame {

struct Rect {
  long left = 0;
  long top = 0;
  long right = 0;
  long bottom = 0;
};

// The app's window buttons, each |width| x |height| logical pixels, at the
// top right of the client area. Dart sends the size it draws them at.
struct Buttons {
  double width = 46;
  double height = 52;
};

enum class Part { kPage, kTop, kTopLeft, kMinimize, kMaximize, kClose };

// What lies at |x|, |y| of a client area |client_width| wide, at |scale|
// physical pixels to a logical one. |top_edge| is the height that resizes
// the window, 0 when it is maximized. A button wins over that edge, so its
// whole area can be clicked.
inline Part PartAt(long x, long y, long client_width, double scale,
                   const Buttons& buttons, long top_edge) {
  if (x < 0 || y < 0 || x >= client_width) return Part::kPage;
  if (y + 0.5 < buttons.height * scale && buttons.width > 0) {
    const double from_right =
        (client_width - x - 0.5) / (buttons.width * scale);
    if (from_right < 1) return Part::kClose;
    if (from_right < 2) return Part::kMaximize;
    if (from_right < 3) return Part::kMinimize;
  }
  if (y >= top_edge) return Part::kPage;
  return x < top_edge ? Part::kTopLeft : Part::kTop;
}

// The screen edges with a taskbar that hides itself.
struct HiddenBars {
  bool left = false;
  bool top = false;
  bool right = false;
  bool bottom = false;
};

// Pixels a maximized window leaves free, so the pointer still reaches a
// hidden taskbar.
constexpr long kHiddenBarRoom = 2;

// The client area of a window at |window|. |system_client| is the area the
// system gives it with a title bar: its sides and bottom stay. A maximized
// window hangs over the screen by its |frame_height|, which the page skips.
inline Rect ClientArea(const Rect& window, const Rect& system_client,
                       bool maximized, long frame_height,
                       const HiddenBars& bars) {
  Rect client = system_client;
  client.top = window.top;
  if (!maximized) return client;
  client.top += frame_height;
  if (bars.left) client.left += kHiddenBarRoom;
  if (bars.top) client.top += kHiddenBarRoom;
  if (bars.right) client.right -= kHiddenBarRoom;
  if (bars.bottom) client.bottom -= kHiddenBarRoom;
  return client;
}

}  // namespace window_frame

#endif  // RUNNER_WINDOW_FRAME_H_
