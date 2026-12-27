#include "tray_card.h"

#include <algorithm>
#include <cmath>
#include <utility>
#include <variant>

namespace {

const flutter::EncodableValue* Find(const flutter::EncodableMap& map,
                                    const char* key) {
  const auto entry = map.find(flutter::EncodableValue(std::string(key)));
  return entry == map.end() ? nullptr : &entry->second;
}

double Number(const flutter::EncodableMap& map, const char* key) {
  const auto* value = Find(map, key);
  if (value == nullptr) return 0;
  if (const auto* number = std::get_if<double>(value)) return *number;
  if (const auto* number = std::get_if<int32_t>(value)) return *number;
  if (const auto* number = std::get_if<int64_t>(value)) {
    return static_cast<double>(*number);
  }
  return 0;
}

}  // namespace

std::optional<TrayCard> TrayCard::From(const flutter::EncodableValue* answer,
                                       double scale) {
  const auto* map =
      answer == nullptr ? nullptr : std::get_if<flutter::EncodableMap>(answer);
  if (map == nullptr) return std::nullopt;
  const auto* value = Find(*map, "pixels");
  const auto* pixels =
      value == nullptr ? nullptr : std::get_if<std::vector<uint8_t>>(value);
  TrayCard card;
  card.width_ = static_cast<int>(Number(*map, "pixelWidth"));
  card.height_ = static_cast<int>(Number(*map, "pixelHeight"));
  if (pixels == nullptr || card.width_ <= 0 || card.height_ <= 0 ||
      pixels->size() != static_cast<size_t>(card.width_) * card.height_ * 4) {
    return std::nullopt;
  }
  card.pixels_ = *pixels;
  // The card fills its picture, so nothing shines through: red and blue
  // trade places and the rest stays.
  for (size_t i = 0; i < card.pixels_.size(); i += 4) {
    std::swap(card.pixels_[i], card.pixels_[i + 2]);
  }
  const int color = static_cast<int>(Number(*map, "color"));
  card.color_ =
      RGB((color >> 16) & 0xff, (color >> 8) & 0xff, color & 0xff);

  const auto* areas = Find(*map, "areas");
  const auto* list =
      areas == nullptr ? nullptr : std::get_if<flutter::EncodableList>(areas);
  if (list != nullptr) {
    for (const auto& entry : *list) {
      const auto* area = std::get_if<flutter::EncodableMap>(&entry);
      if (area == nullptr) continue;
      const auto* action = Find(*area, "action");
      const auto* name =
          action == nullptr ? nullptr : std::get_if<std::string>(action);
      if (name == nullptr) continue;
      const double left = Number(*area, "left");
      const double top = Number(*area, "top");
      card.areas_.push_back(
          {*name,
           {std::lround(left * scale), std::lround(top * scale),
            std::lround((left + Number(*area, "width")) * scale),
            std::lround((top + Number(*area, "height")) * scale)}});
    }
  }
  return card;
}

bool TrayCard::Has(const std::string& action) const {
  return std::any_of(
      areas_.begin(), areas_.end(),
      [&action](const Area& area) { return area.action == action; });
}

std::string TrayCard::ActionAt(POINT screen) const {
  if (!PtInRect(&shown_, screen)) {
    return Has("playPause") ? "playPause" : "show";
  }
  const POINT point = {screen.x - shown_.left, screen.y - shown_.top};
  for (const auto& area : areas_) {
    if (PtInRect(&area.bounds, point)) return area.action;
  }
  return "show";
}

void TrayCard::Measure(MEASUREITEMSTRUCT* item, UINT dpi) const {
  // The menu adds the room of a check mark to the width.
  const int check = GetSystemMetricsForDpi(SM_CXMENUCHECK, dpi);
  item->itemWidth = static_cast<UINT>(std::max(1, width_ - check));
  item->itemHeight = static_cast<UINT>(height_);
}

void TrayCard::Draw(const DRAWITEMSTRUCT& item) {
  const RECT& place = item.rcItem;
  RECT screen = {};
  if (GetMenuItemRect(nullptr, reinterpret_cast<HMENU>(item.hwndItem), 0,
                      &screen)) {
    shown_ = screen;
  }
  // A menu wider than the card goes on in its color.
  if (const HBRUSH brush = CreateSolidBrush(color_)) {
    FillRect(item.hDC, &place, brush);
    DeleteObject(brush);
  }
  BITMAPINFO info = {};
  info.bmiHeader.biSize = sizeof(info.bmiHeader);
  info.bmiHeader.biWidth = width_;
  info.bmiHeader.biHeight = -height_;
  info.bmiHeader.biPlanes = 1;
  info.bmiHeader.biBitCount = 32;
  info.bmiHeader.biCompression = BI_RGB;
  SetDIBitsToDevice(item.hDC, place.left, place.top,
                    static_cast<DWORD>(width_), static_cast<DWORD>(height_), 0,
                    0, 0, static_cast<UINT>(height_), pixels_.data(), &info,
                    DIB_RGB_COLORS);
}
