#ifndef RUNNER_GRAPHICS_ENVIRONMENT_H_
#define RUNNER_GRAPHICS_ENVIRONMENT_H_

#include <cstdlib>
#include <cstring>
#include <fstream>
#include <string>

// #1226: the 5.6 window turned black between redraws on Zorin OS.
// Keep GTK's frame and the single-sample renderer there. Other Ubuntu
// derivatives share ID_LIKE, so match only the distribution's own ID.
inline bool is_zorin_os(std::istream& release) {
  std::string line;
  while (std::getline(release, line)) {
    if (line.compare(0, 3, "ID=") == 0) {
      return line == "ID=zorin" || line == "ID=\"zorin\"" ||
             line == "ID='zorin'";
    }
  }
  return false;
}

struct WindowGraphics {
  bool impeller;
  bool system_title_bar;
};

// #1245: the NVIDIA workaround below selects software Mesa before GTK
// starts. EGL_MESA_query_driver is optional, including on Wayland.
inline bool software_rendering_requested(const char* renderer,
                                         const char* glx_vendor,
                                         const char* software) {
  return (renderer && std::strcmp(renderer, "software") == 0) ||
         (glx_vendor && std::strcmp(glx_vendor, "mesa") == 0 && software &&
          std::strcmp(software, "1") == 0);
}

// Mesa can run OpenGL on the CPU. Keep the normal animation policy for
// unrecognized drivers, including when EGL cannot report a driver at all.
inline bool is_software_driver(const char* driver) {
  return driver && (std::strcmp(driver, "swrast") == 0 ||
                    std::strcmp(driver, "kms_swrast") == 0 ||
                    std::strcmp(driver, "llvmpipe") == 0 ||
                    std::strcmp(driver, "softpipe") == 0);
}

inline WindowGraphics window_graphics(bool zorin, bool nvidia,
                                      const char* impeller,
                                      const char* title_bar,
                                      bool software_rendering = false) {
  // Multisampling a full window on the CPU is expensive even when just a
  // progress line changes. Keep explicit choices on every driver.
  bool use_impeller = !zorin && !nvidia && !software_rendering;
  if (impeller && std::strcmp(impeller, "1") == 0) use_impeller = true;
  if (impeller && std::strcmp(impeller, "0") == 0) use_impeller = false;
  const bool system = title_bar && std::strcmp(title_bar, "system") == 0;
  const bool app = title_bar && std::strcmp(title_bar, "app") == 0;
  return {use_impeller, system || (zorin && !app)};
}

// The proprietary NVIDIA driver can also break the non-Impeller renderer
// on 620.85.02 and on Zorin OS with the 580 branch (#1226). Select Mesa
// before GTK opens a display, respecting explicit renderer choices.
inline void configure_graphics(const char* driver_version, const char* mesa,
                               const char* os_release) {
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
  if (!(driver >> version)) return;
  if (version != "620.85.02") {
    if (version != "580" && version.compare(0, 4, "580.") != 0) return;
    std::ifstream release(os_release);
    if (!is_zorin_os(release)) return;
  }
  if (!std::ifstream(mesa).good()) return;
  setenv("__EGL_VENDOR_LIBRARY_FILENAMES", mesa, 0);
  setenv("__GLX_VENDOR_LIBRARY_NAME", "mesa", 0);
  setenv("LIBGL_ALWAYS_SOFTWARE", "1", 0);
}

#endif  // RUNNER_GRAPHICS_ENVIRONMENT_H_
