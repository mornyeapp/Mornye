#ifndef RUNNER_TRAY_CARD_H_
#define RUNNER_TRAY_CARD_H_

#include <windows.h>

#include <flutter/encodable_value.h>

#include <cstdint>
#include <optional>
#include <string>
#include <vector>

// The card of the song and the downloads on top of the tray icon's menu. The
// app draws it (lib/widgets/desktop/desktop_tray_card.dart); the menu shows
// the picture as an item of its own.
class TrayCard {
 public:
  // The card the app answered with at |scale|, or none when it had none.
  static std::optional<TrayCard> From(const flutter::EncodableValue* answer,
                                      double scale);

  // Whether the card has a place for |action|.
  bool Has(const std::string& action) const;

  // What a click at |screen| is for: the button there, "show" beside the
  // buttons, and "playPause" for the Enter key, with the pointer elsewhere.
  std::string ActionAt(POINT screen) const;

  void Measure(MEASUREITEMSTRUCT* item, UINT dpi) const;
  void Draw(const DRAWITEMSTRUCT& item);

 private:
  struct Area {
    std::string action;
    RECT bounds;
  };

  TrayCard() = default;

  // In physical pixels, like the areas.
  int width_ = 0;
  int height_ = 0;
  // Top down, 32 bits each, in the order GDI reads them.
  std::vector<uint8_t> pixels_;
  std::vector<Area> areas_;
  COLORREF color_ = 0;

  // Where the open menu shows the card.
  RECT shown_ = {};
};

#endif  // RUNNER_TRAY_CARD_H_
