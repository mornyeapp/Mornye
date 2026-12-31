#include "graphics_environment.h"
#include "my_application.h"
#include "system_unwinder.h"

int main(int argc, char** argv) {
  use_system_unwinder(argv);
  configure_graphics("/sys/module/nvidia/version",
                     "/usr/share/glvnd/egl_vendor.d/50_mesa.json",
                     "/etc/os-release");
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
