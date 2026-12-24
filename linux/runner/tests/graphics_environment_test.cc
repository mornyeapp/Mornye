#include "../graphics_environment.h"

#include <cassert>
#include <sstream>

int main() {
  std::istringstream release("NAME=\"Zorin OS\"\nID=zorin\nID_LIKE=ubuntu\n");
  std::istringstream quoted("ID=\"zorin\"\n");
  std::istringstream other("ID_LIKE=zorin\nID=ubuntu\n");
  std::istringstream missing;
  assert(is_zorin_os(release));
  assert(is_zorin_os(quoted));
  assert(!is_zorin_os(other));
  assert(!is_zorin_os(missing));

  auto zorin = window_graphics(true, false, nullptr, nullptr);
  assert(!zorin.impeller && zorin.system_title_bar);
  auto forced = window_graphics(true, false, "1", "app");
  assert(forced.impeller && !forced.system_title_bar);
  auto ordinary = window_graphics(false, false, nullptr, nullptr);
  assert(ordinary.impeller && !ordinary.system_title_bar);
  auto nvidia = window_graphics(false, true, nullptr, nullptr);
  assert(!nvidia.impeller && !nvidia.system_title_bar);
  auto legacy = window_graphics(false, false, "0", "system");
  assert(!legacy.impeller && legacy.system_title_bar);
  assert(window_graphics(false, true, "1", nullptr).impeller);
}
