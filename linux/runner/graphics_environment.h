#ifndef RUNNER_GRAPHICS_ENVIRONMENT_H_
#define RUNNER_GRAPHICS_ENVIRONMENT_H_

#include <cstdlib>
#include <cstring>
#include <fstream>
#include <string>

// On 620.85.02 NVIDIA also corrupts the non-Impeller renderer. Select Mesa
// before GTK opens a display, respecting explicit renderer choices.
inline void configure_graphics(const char* driver_version, const char* mesa) {
  const char* impeller = std::getenv("MORNYE_IMPELLER");
  const char* software = std::getenv("LIBGL_ALWAYS_SOFTWARE");
  if (std::getenv("__EGL_VENDOR_LIBRARY_FILENAMES") ||
      std::getenv("__EGL_VENDOR_LIBRARY_DIRS") ||
      std::getenv("__GLX_VENDOR_LIBRARY_NAME") ||
      (software && std::strcmp(software, "1") != 0) ||
      (impeller && std::strcmp(impeller, "1") == 0)) {
    return;
  }
  std::string version;
  std::ifstream driver(driver_version);
  if (driver >> version && version == "620.85.02" && std::ifstream(mesa).good()) {
    setenv("__EGL_VENDOR_LIBRARY_FILENAMES", mesa, 0);
    setenv("__GLX_VENDOR_LIBRARY_NAME", "mesa", 0);
    setenv("LIBGL_ALWAYS_SOFTWARE", "1", 0);
  }
}

#endif  // RUNNER_GRAPHICS_ENVIRONMENT_H_
