#include "../graphics_environment.h"

#include <unistd.h>

#include <cassert>
#include <sstream>

static void check_driver_selection() {
  // Simulate sysfs and os-release in this test process only.
  char driver[] = "/tmp/mornye-driver-XXXXXX";
  char release[] = "/tmp/mornye-release-XXXXXX";
  const int driver_fd = mkstemp(driver);
  const int release_fd = mkstemp(release);
  assert(driver_fd >= 0 && release_fd >= 0);
  close(driver_fd);
  close(release_fd);
  const auto reset = [] {
    unsetenv("MORNYE_IMPELLER");
    unsetenv("LIBGL_ALWAYS_SOFTWARE");
    unsetenv("__GLX_VENDOR_LIBRARY_NAME");
    unsetenv("__EGL_VENDOR_LIBRARY_FILENAMES");
    unsetenv("__EGL_VENDOR_LIBRARY_DIRS");
  };
  reset();
  std::ofstream(driver) << "580.119.02\n";
  std::ofstream(release) << "ID=ubuntu\nID_LIKE=zorin\n";
  configure_graphics(driver, "/dev/null", release);
  assert(!std::getenv("LIBGL_ALWAYS_SOFTWARE"));

  std::ofstream(release) << "ID=zorin\n";
  configure_graphics(driver, "", release);
  configure_graphics("", "/dev/null", release);
  assert(!std::getenv("LIBGL_ALWAYS_SOFTWARE"));
  setenv("MORNYE_IMPELLER", "1", 1);
  configure_graphics(driver, "/dev/null", release);
  assert(!std::getenv("__EGL_VENDOR_LIBRARY_FILENAMES"));
  reset();
  setenv("__GLX_VENDOR_LIBRARY_NAME", "nvidia", 1);
  configure_graphics(driver, "/dev/null", release);
  assert(!std::getenv("LIBGL_ALWAYS_SOFTWARE"));
  reset();
  configure_graphics(driver, "/dev/null", release);
  assert(software_rendering_requested(
      nullptr, std::getenv("__GLX_VENDOR_LIBRARY_NAME"),
      std::getenv("LIBGL_ALWAYS_SOFTWARE")));
  const char* selected = std::getenv("__EGL_VENDOR_LIBRARY_FILENAMES");
  assert(selected && std::strcmp(selected, "/dev/null") == 0);

  reset();
  std::ofstream(driver) << "5800.10\n";
  configure_graphics(driver, "/dev/null", release);
  assert(!std::getenv("LIBGL_ALWAYS_SOFTWARE"));
  std::ofstream(driver) << "620.85.02\n";
  configure_graphics(driver, "/dev/null", "");
  assert(std::getenv("LIBGL_ALWAYS_SOFTWARE"));
  reset();
  unlink(driver);
  unlink(release);
}

int main() {
  check_driver_selection();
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
