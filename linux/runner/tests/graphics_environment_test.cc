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

  assert(software_rendering_requested("software", nullptr, nullptr));
  assert(software_rendering_requested(nullptr, "mesa", "1"));
  assert(!software_rendering_requested(nullptr, "mesa", "0"));
  assert(!software_rendering_requested(nullptr, "mesa", nullptr));
  assert(!software_rendering_requested(nullptr, "nvidia", "1"));
  assert(!software_rendering_requested(nullptr, nullptr, nullptr));

  assert(is_software_driver("swrast"));
  assert(is_software_driver("kms_swrast"));
  assert(is_software_driver("llvmpipe"));
  assert(is_software_driver("softpipe"));
  assert(!is_software_driver("iris"));
  assert(!is_software_driver("radeonsi"));
  assert(!is_software_driver("other_swrast"));
  assert(!is_software_driver(nullptr));

  auto zorin = window_graphics(true, false, nullptr, nullptr);
  assert(!zorin.impeller && zorin.system_title_bar);
  auto forced = window_graphics(true, false, "1", "app");
  assert(forced.impeller && !forced.system_title_bar);
  auto ordinary = window_graphics(false, false, nullptr, nullptr);
  assert(ordinary.impeller && !ordinary.system_title_bar);
  auto cpu = window_graphics(false, false, nullptr, nullptr, true);
  assert(!cpu.impeller && !cpu.system_title_bar);
  assert(window_graphics(false, false, "1", nullptr, true).impeller);
  assert(!window_graphics(false, false, "0", nullptr, true).impeller);
  auto cpu_system = window_graphics(false, false, nullptr, "system", true);
  assert(cpu_system.system_title_bar);
  auto nvidia = window_graphics(false, true, nullptr, nullptr);
  assert(!nvidia.impeller && !nvidia.system_title_bar);
  auto legacy = window_graphics(false, false, "0", "system");
  assert(!legacy.impeller && legacy.system_title_bar);
  assert(window_graphics(false, true, "1", nullptr).impeller);
}
