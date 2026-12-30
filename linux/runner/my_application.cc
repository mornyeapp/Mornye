#include "my_application.h"

#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <dlfcn.h>
#include <flutter_linux/flutter_linux.h>
#include <gio/gio.h>
#include <math.h>
#include <stdlib.h>
#include <string.h>
#ifdef GDK_WINDOWING_WAYLAND
#include <gdk/gdkwayland.h>
#endif
#ifdef GDK_WINDOWING_X11
#include <gdk/gdkx.h>
#endif

#include "flutter/generated_plugin_registrant.h"
#include "graphics_environment.h"
#include "url_scheme.h"

// Smallest window, in logical pixels, that the desktop layouts support: a
// phone's width, and the height of the player alone.
static constexpr gint kMinimumWidth = 360;
static constexpr gint kMinimumHeight = 180;

// Gap, in logical pixels, between a new mini player and the screen corner.
static constexpr gint kMiniPlayerScreenInset = 16;

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;

  GtkWindow* window;
  // Answers lib/widgets/desktop/desktop_window.dart.
  FlMethodChannel* window_channel;
  GObject* indicator;
  gchar* tray_icon;
  gboolean tray_connected;
  gboolean hide_on_close;
  gboolean tray_hidden;
  GHashTable* hot_keys;
  FlMethodChannel* audio_channel;
  FlValue* pending_audio;
  gboolean audio_ready;
  // Runs what the desktop entry's actions ask for.
  FlMethodChannel* app_action_channel;
  gboolean app_actions_ready;
  gchar* pending_app_action;
  GtkWidget* header_bar;
  // The page reaches the window's top edge and draws the window buttons
  // (lib/widgets/desktop/desktop_window_buttons.dart).
  gboolean own_title_bar;
  gboolean software_rendering;
  gboolean borderless;

  gboolean mini_player;
  gint restore_x;
  gint restore_y;
  gint restore_width;
  gint restore_height;
  gboolean restore_maximized;
  gboolean restore_decorated;

  // The full window's size and place while it is neither maximized nor full
  // screen, kept for the next launch.
  gint normal_x;
  gint normal_y;
  gint normal_width;
  gint normal_height;

  // Where the mini player last sat, by its top-left corner.
  gboolean has_mini_player_origin;
  gint mini_player_x;
  gint mini_player_y;
};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

// Keep the indicator optional on desktops without a notification area.
// GTK types registered by the library stay alive for the process lifetime.
struct IndicatorApi {
  GObject* (*create)(const gchar*, const gchar*, int);
  void (*set_menu)(GObject*, GtkMenu*);
  void (*set_status)(GObject*, int);
};

static IndicatorApi load_indicator() {
  void* library = dlopen("libayatana-appindicator3.so.1", RTLD_NOW | RTLD_LOCAL);
  if (!library) {
    library = dlopen("libappindicator3.so.1", RTLD_NOW | RTLD_LOCAL);
  }
  if (!library) return {};
  return {
      reinterpret_cast<decltype(IndicatorApi::create)>(
          dlsym(library, "app_indicator_new")),
      reinterpret_cast<decltype(IndicatorApi::set_menu)>(
          dlsym(library, "app_indicator_set_menu")),
      reinterpret_cast<decltype(IndicatorApi::set_status)>(
          dlsym(library, "app_indicator_set_status")),
  };
}

static void restore_tray_window(MyApplication* self) {
  self->tray_hidden = FALSE;
  if (self->window) gtk_window_present(self->window);
}

static void save_window_state(MyApplication* self);

static gboolean tray_close_cb(GtkWidget*, GdkEvent*, gpointer data) {
  auto* self = MY_APPLICATION(data);
  save_window_state(self);
  if (!self->hide_on_close) return FALSE;
  if (self->tray_connected) {
    self->tray_hidden = TRUE;
    gtk_widget_hide(GTK_WIDGET(self->window));
  } else {
    gtk_window_iconify(self->window);
  }
  return TRUE;
}

static void tray_connection_cb(GObject*, gboolean connected, gpointer data) {
  auto* self = MY_APPLICATION(data);
  self->tray_connected = connected;
  if (!connected && self->tray_hidden) restore_tray_window(self);
}

static void tray_action_cb(GtkMenuItem* item, gpointer data) {
  auto* self = MY_APPLICATION(data);
  const auto* key = static_cast<const gchar*>(
      g_object_get_data(G_OBJECT(item), "action"));
  if (!key || !self->window) return;
  if (strcmp(key, "quit") == 0) {
    self->hide_on_close = FALSE;
    gtk_window_close(self->window);
    return;
  }
  if (strcmp(key, "show") == 0 || strcmp(key, "downloads") == 0 ||
      strcmp(key, "recognize") == 0) {
    restore_tray_window(self);
    if (strcmp(key, "show") == 0) return;
  }
  g_autoptr(FlValue) action = fl_value_new_string(key);
  fl_method_channel_invoke_method(self->window_channel, "trayAction", action,
                                  nullptr, nullptr, nullptr);
}

static void set_tray_menu(MyApplication* self, FlValue* args) {
  if (!args || fl_value_get_type(args) != FL_VALUE_TYPE_MAP) return;
  FlValue* hide = fl_value_lookup_string(args, "hide");
  self->hide_on_close = hide && fl_value_get_type(hide) == FL_VALUE_TYPE_BOOL &&
                        fl_value_get_bool(hide);
  static const IndicatorApi api = load_indicator();
  if (!api.create || !api.set_menu || !api.set_status) return;
  if (!fl_value_lookup_string(args, "show")) {
    if (self->tray_hidden) restore_tray_window(self);
    if (self->indicator) api.set_status(self->indicator, 0);  // Passive.
    return;
  }
  if (!self->indicator) {
    self->indicator = api.create("mornye", self->tray_icon ? self->tray_icon
                                                           : "mornye", 0);
    if (!self->indicator) return;
    g_signal_connect(self->indicator, "connection-changed",
                     G_CALLBACK(tray_connection_cb), self);
  }
  GtkWidget* menu = gtk_menu_new();
  const gchar* keys[] = {"show", "title", "previous", "playPause",
                         "next", "stop", "downloads", "recognize", "quit"};
  for (const auto* key : keys) {
    FlValue* value = fl_value_lookup_string(args, key);
    if (!value || fl_value_get_type(value) != FL_VALUE_TYPE_STRING) continue;
    const bool title = strcmp(key, "title") == 0;
    if (title || strcmp(key, "downloads") == 0 || strcmp(key, "quit") == 0) {
      gtk_menu_shell_append(GTK_MENU_SHELL(menu), gtk_separator_menu_item_new());
    }
    GtkWidget* item = gtk_menu_item_new_with_label(fl_value_get_string(value));
    if (title) {
      gtk_widget_set_sensitive(item, FALSE);
    } else {
      g_object_set_data_full(G_OBJECT(item), "action", g_strdup(key), g_free);
      g_signal_connect_object(item, "activate", G_CALLBACK(tray_action_cb),
                              self, GConnectFlags(0));
    }
    gtk_menu_shell_append(GTK_MENU_SHELL(menu), item);
  }
  gtk_widget_show_all(menu);
  api.set_menu(self->indicator, GTK_MENU(menu));  // Sinks the floating ref.
  api.set_status(self->indicator, 1);  // Active.
}

static void audio_method_call_cb(FlMethodChannel* /*channel*/,
                                FlMethodCall* call, gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (strcmp(fl_method_call_get_name(call), "takePending") != 0) {
    fl_method_call_respond_not_implemented(call, nullptr);
    return;
  }
  self->audio_ready = TRUE;
  fl_method_call_respond_success(call, self->pending_audio, nullptr);
  g_clear_pointer(&self->pending_audio, fl_value_unref);
  self->pending_audio = fl_value_new_list();
}

// Ids of AppAction (lib/services/app_actions.dart), as the desktop entry
// passes them.
static constexpr const gchar* kAppActions[] = {"shuffle", "loved", "recognize",
                                               "search"};
static constexpr gchar kActionPrefix[] = "--action=";

// The action a command line asks for, null for none. It has to be the only
// argument: a web link is the first one, whatever it carries.
static const gchar* app_action_argument(gchar** arguments, gint count) {
  if (count != 2 || !g_str_has_prefix(arguments[1], kActionPrefix)) {
    return nullptr;
  }
  const gchar* id = arguments[1] + strlen(kActionPrefix);
  for (const gchar* action : kAppActions) {
    if (strcmp(id, action) == 0) return action;
  }
  return nullptr;
}

static void app_action_finished(GObject* channel, GAsyncResult* result,
                                gpointer user_data) {
  g_autoptr(MyApplication) self = MY_APPLICATION(user_data);
  g_autoptr(FlMethodResponse) response = fl_method_channel_invoke_method_finish(
      FL_METHOD_CHANNEL(channel), result, nullptr);
  if (response == nullptr) return;
  FlValue* ran = fl_method_response_get_result(response, nullptr);
  // Nothing to play: the page that opened instead says so.
  if (ran != nullptr && fl_value_get_type(ran) == FL_VALUE_TYPE_BOOL &&
      !fl_value_get_bool(ran)) {
    restore_tray_window(self);
  }
}

// Search and Identify open a page, so they bring the window back. The others
// play behind it.
static void run_app_action(MyApplication* self, const gchar* action) {
  if (!self->app_actions_ready) {
    g_free(self->pending_app_action);
    self->pending_app_action = g_strdup(action);
    return;
  }
  if (strcmp(action, "search") == 0 || strcmp(action, "recognize") == 0) {
    restore_tray_window(self);
  } else {
    // No window answers the launch, so end the desktop's busy pointer.
    gdk_notify_startup_complete();
  }
  g_autoptr(FlValue) id = fl_value_new_string(action);
  fl_method_channel_invoke_method(self->app_action_channel, "run", id, nullptr,
                                  app_action_finished, g_object_ref(self));
}

static void app_action_method_call_cb(FlMethodChannel* /*channel*/,
                                      FlMethodCall* call, gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  const gchar* method = fl_method_call_get_name(call);
  if (strcmp(method, "ready") == 0) {
    fl_method_call_respond_success(call, nullptr, nullptr);
    self->app_actions_ready = TRUE;
    g_autofree gchar* pending = g_steal_pointer(&self->pending_app_action);
    if (pending != nullptr) run_app_action(self, pending);
  } else if (strcmp(method, "titles") == 0) {
    // The desktop reads the titles from the installed desktop entry.
    fl_method_call_respond_success(call, nullptr, nullptr);
  } else {
    fl_method_call_respond_not_implemented(call, nullptr);
  }
}

static const gchar* window_mode(MyApplication* self) {
  GdkWindow* window = gtk_widget_get_window(GTK_WIDGET(self->window));
  if (window != nullptr &&
      (gdk_window_get_state(window) & GDK_WINDOW_STATE_FULLSCREEN)) {
    return "fullscreen";
  }
  return self->borderless ? "borderless" : "windowed";
}

static void notify_window_mode(MyApplication* self) {
  if (self->window_channel == nullptr) return;
  const gchar* mode = window_mode(self);
  if (self->header_bar != nullptr) {
    gtk_widget_set_visible(self->header_bar,
                           !self->mini_player && !self->borderless &&
                               strcmp(mode, "fullscreen") != 0);
  }
  g_autoptr(FlValue) value = fl_value_new_string(mode);
  fl_method_channel_invoke_method(self->window_channel, "windowModeChanged",
                                  value, nullptr, nullptr, nullptr);
}

// The window buttons, by their names in a decoration layout and in Dart.
static constexpr const gchar* kWindowButtons[] = {"minimize", "maximize",
                                                  "close"};

// Query Flutter's initialized display once without binding a GL context.
static bool uses_software_rendering(GdkDisplay* display) {
  if (software_rendering_requested(g_getenv("FLUTTER_LINUX_RENDERER"),
                                   g_getenv("__GLX_VENDOR_LIBRARY_NAME"),
                                   g_getenv("LIBGL_ALWAYS_SOFTWARE"))) {
    return true;
  }
  const auto get_display = reinterpret_cast<PFNEGLGETPLATFORMDISPLAYEXTPROC>(
      eglGetProcAddress("eglGetPlatformDisplayEXT"));
  if (!get_display) return false;
  EGLDisplay egl = EGL_NO_DISPLAY;
#ifdef GDK_WINDOWING_WAYLAND
  if (GDK_IS_WAYLAND_DISPLAY(display)) {
    egl = get_display(EGL_PLATFORM_WAYLAND_EXT,
                      gdk_wayland_display_get_wl_display(display), nullptr);
  }
#endif
#ifdef GDK_WINDOWING_X11
  if (GDK_IS_X11_DISPLAY(display)) {
    egl = get_display(EGL_PLATFORM_X11_EXT,
                      gdk_x11_display_get_xdisplay(display), nullptr);
  }
#endif
  if (egl == EGL_NO_DISPLAY) return false;
  const char* extensions = eglQueryString(egl, EGL_EXTENSIONS);
  if (!extensions) return false;
  g_auto(GStrv) names = g_strsplit(extensions, " ", -1);
  if (!g_strv_contains(names, "EGL_MESA_query_driver")) return false;
  const auto driver = reinterpret_cast<PFNEGLGETDISPLAYDRIVERNAMEPROC>(
      eglGetProcAddress("eglGetDisplayDriverName"));
  return driver && is_software_driver(driver(egl));
}

// The frame as desktop_window.dart reads it, with the window buttons the
// desktop shows on its windows (GNOME shows only close by default).
static FlValue* window_frame(MyApplication* self) {
  GdkWindow* window = gtk_widget_get_window(GTK_WIDGET(self->window));
  FlValue* frame = fl_value_new_map();
  fl_value_set_string_take(frame, "ownTitleBar",
                           fl_value_new_bool(self->own_title_bar));
  fl_value_set_string_take(frame, "softwareRendering",
                           fl_value_new_bool(self->software_rendering));
  fl_value_set_string_take(
      frame, "maximized",
      fl_value_new_bool(window != nullptr &&
                        (gdk_window_get_state(window) &
                         GDK_WINDOW_STATE_MAXIMIZED) != 0));
  g_autofree gchar* layout = nullptr;
  g_object_get(gtk_widget_get_settings(GTK_WIDGET(self->window)),
               "gtk-decoration-layout", &layout, nullptr);
  if (layout != nullptr) {
    FlValue* buttons = fl_value_new_list();
    for (const gchar* button : kWindowButtons) {
      if (strstr(layout, button) != nullptr) {
        fl_value_append_take(buttons, fl_value_new_string(button));
      }
    }
    fl_value_set_string_take(frame, "buttons", buttons);
  }
  return frame;
}

static void notify_window_frame(MyApplication* self) {
  if (self->window_channel == nullptr) return;
  g_autoptr(FlValue) frame = window_frame(self);
  fl_method_channel_invoke_method(self->window_channel, "windowFrameChanged",
                                  frame, nullptr, nullptr, nullptr);
}

static gboolean window_state_cb(GtkWidget* widget, GdkEventWindowState* event,
                                gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  if (event->changed_mask & GDK_WINDOW_STATE_FULLSCREEN) {
    notify_window_mode(self);
  }
  if (event->changed_mask & GDK_WINDOW_STATE_MAXIMIZED) {
    notify_window_frame(self);
  }
  return FALSE;
}

static gboolean set_window_mode(MyApplication* self, const gchar* mode) {
  if (self->window == nullptr || self->mini_player || mode == nullptr)
    return FALSE;
  if (strcmp(mode, "fullscreen") == 0) {
    gtk_window_fullscreen(self->window);
  } else if (strcmp(mode, "borderless") == 0 || strcmp(mode, "windowed") == 0) {
    self->borderless = strcmp(mode, "borderless") == 0;
    gtk_window_unfullscreen(self->window);
    gtk_window_set_decorated(self->window, !self->borderless);
  } else {
    return FALSE;
  }
  notify_window_mode(self);
  return TRUE;
}

// Whether to render with Impeller. Flutter 3.50 draws Impeller frames into a
// multisample buffer that has no texture, and composites drivers it does not
// trust to blit (NVIDIA among them) from that missing texture: the window
// stays blank. Without Impeller the frame has a texture. MORNYE_IMPELLER=1
// or =0 overrides the choice.
static WindowGraphics display_settings(bool software_rendering) {
  std::ifstream release("/etc/os-release");
  return window_graphics(
      is_zorin_os(release),
      g_file_test("/proc/driver/nvidia/version", G_FILE_TEST_EXISTS),
      g_getenv("MORNYE_IMPELLER"), g_getenv("MORNYE_TITLE_BAR"),
      software_rendering);
}

// Whether the page can take the title bar's place. GTK then draws the
// window's shadow and resize edges, for which an X11 window manager has to
// know GTK's frame; others, such as i3, keep their own title bar.
static gboolean supports_own_title_bar(GtkWindow* window) {
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    return gdk_screen_is_composited(screen) &&
           gdk_screen_get_rgba_visual(screen) != nullptr &&
           gdk_x11_screen_supports_net_wm_hint(
               screen, gdk_atom_intern_static_string("_GTK_FRAME_EXTENTS"));
  }
#endif
  return TRUE;
}

// Takes the title bar off |window|. A title bar that never shows leaves GTK
// drawing the shadow and the resize edges, now around square corners.
static void hide_title_bar(GtkWindow* window) {
  gtk_window_set_titlebar(window, gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0));
  gtk_style_context_add_class(gtk_widget_get_style_context(GTK_WIDGET(window)),
                              "own-title-bar");
  g_autoptr(GtkCssProvider) style = gtk_css_provider_new();
  gtk_css_provider_load_from_data(
      style, "window.own-title-bar decoration { border-radius: 0; }", -1,
      nullptr);
  gtk_style_context_add_provider_for_screen(
      gtk_window_get_screen(window), GTK_STYLE_PROVIDER(style),
      GTK_STYLE_PROVIDER_PRIORITY_APPLICATION);
}

static void set_minimum_size(GtkWindow* window, gint width, gint height) {
  GdkGeometry geometry = {};
  geometry.min_width = width;
  geometry.min_height = height;
  gtk_window_set_geometry_hints(window, nullptr, &geometry, GDK_HINT_MIN_SIZE);
}

// Wayland tells no window its place, so only the size is kept there.
static gboolean knows_window_place(GtkWindow* window) {
#ifdef GDK_WINDOWING_X11
  return GDK_IS_X11_SCREEN(gtk_window_get_screen(window));
#else
  return FALSE;
#endif
}

static void remember_window_place(MyApplication* self) {
  if (self->window == nullptr || self->mini_player ||
      gtk_window_is_maximized(self->window) ||
      strcmp(window_mode(self), "fullscreen") == 0) {
    return;
  }
  gtk_window_get_size(self->window, &self->normal_width, &self->normal_height);
  gtk_window_get_position(self->window, &self->normal_x, &self->normal_y);
}

static void size_allocate_cb(GtkWidget*, GdkRectangle*, gpointer user_data) {
  remember_window_place(MY_APPLICATION(user_data));
}

static gchar* window_state_path() {
  return g_build_filename(g_get_user_config_dir(), APPLICATION_ID,
                          "window.ini", nullptr);
}

static void save_window_state(MyApplication* self) {
  remember_window_place(self);
  if (self->window == nullptr || self->normal_width <= 0) return;
  g_autoptr(GKeyFile) state = g_key_file_new();
  g_key_file_set_integer(state, "Window", "width", self->normal_width);
  g_key_file_set_integer(state, "Window", "height", self->normal_height);
  if (knows_window_place(self->window)) {
    g_key_file_set_integer(state, "Window", "x", self->normal_x);
    g_key_file_set_integer(state, "Window", "y", self->normal_y);
  }
  g_key_file_set_boolean(state, "Window", "maximized",
                         self->mini_player
                             ? self->restore_maximized
                             : gtk_window_is_maximized(self->window));
  g_autofree gchar* path = window_state_path();
  g_autofree gchar* directory = g_path_get_dirname(path);
  g_mkdir_with_parents(directory, 0700);
  g_key_file_save_to_file(state, path, nullptr);
}

// Whether enough of a title bar at |x|, |y| lies on a connected screen to
// move the window by it.
static gboolean title_bar_reachable(GtkWindow* window, gint x, gint y,
                                    gint width) {
  const GdkRectangle bar = {x, y, width, 40};
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window));
  for (gint i = 0; i < gdk_display_get_n_monitors(display); ++i) {
    GdkRectangle work;
    GdkRectangle shown;
    gdk_monitor_get_workarea(gdk_display_get_monitor(display, i), &work);
    if (gdk_rectangle_intersect(&bar, &work, &shown) && shown.width >= 160 &&
        shown.height >= 20) {
      return TRUE;
    }
  }
  return FALSE;
}

// Gives the window, before it shows, the size and place of the last launch.
static void restore_window_state(MyApplication* self) {
  g_autofree gchar* path = window_state_path();
  g_autoptr(GKeyFile) state = g_key_file_new();
  if (!g_key_file_load_from_file(state, path, G_KEY_FILE_NONE, nullptr)) return;
  const gint width = g_key_file_get_integer(state, "Window", "width", nullptr);
  const gint height =
      g_key_file_get_integer(state, "Window", "height", nullptr);
  if (width < kMinimumWidth || height < kMinimumHeight) return;
  gtk_window_set_default_size(self->window, width, height);
  if (knows_window_place(self->window) &&
      g_key_file_has_key(state, "Window", "x", nullptr) &&
      g_key_file_has_key(state, "Window", "y", nullptr)) {
    const gint x = g_key_file_get_integer(state, "Window", "x", nullptr);
    const gint y = g_key_file_get_integer(state, "Window", "y", nullptr);
    if (title_bar_reachable(self->window, x, y, width)) {
      gtk_window_move(self->window, x, y);
      // A window that opens maximized tells no other place.
      self->normal_x = x;
      self->normal_y = y;
    }
  }
  self->normal_width = width;
  self->normal_height = height;
  if (g_key_file_get_boolean(state, "Window", "maximized", nullptr)) {
    gtk_window_maximize(self->window);
  }
}

// Turns the window into a small undecorated panel of |width| x |height| that
// stays above other windows, or resizes the panel when it already shows. It
// keeps its top-left corner when it resizes and opens where it last sat
// (first at the top right of the screen). Wayland compositors decide the
// position and stacking themselves, so there it only shrinks.
static gboolean open_mini_player(MyApplication* self, gdouble width,
                                 gdouble height) {
  GtkWindow* window = self->window;
  if (window == nullptr) return FALSE;
  GdkWindow* gdk_window = gtk_widget_get_window(GTK_WIDGET(window));
  if (gdk_window != nullptr &&
      (gdk_window_get_state(gdk_window) & GDK_WINDOW_STATE_FULLSCREEN)) {
    return FALSE;
  }
  const gint panel_width = static_cast<gint>(lround(width));
  const gint panel_height = static_cast<gint>(lround(height));

  gint x = 0;
  gint y = 0;
  const gboolean opening = !self->mini_player;
  if (opening) {
    self->restore_maximized = gtk_window_is_maximized(window);
    gtk_window_get_position(window, &self->restore_x, &self->restore_y);
    if (!self->restore_maximized) {
      gtk_window_get_size(window, &self->restore_width,
                          &self->restore_height);
    } else {
      // The maximized size is not a size to come back to.
      if (self->normal_width > 0) {
        self->restore_width = self->normal_width;
        self->restore_height = self->normal_height;
        self->restore_x = self->normal_x;
        self->restore_y = self->normal_y;
      } else {
        self->restore_width = 1280;
        self->restore_height = 800;
      }
      gtk_window_unmaximize(window);
    }
    self->mini_player = TRUE;
    self->restore_decorated = gtk_window_get_decorated(window);
    gtk_window_set_decorated(window, FALSE);
    if (self->header_bar != nullptr) gtk_widget_hide(self->header_bar);
    gtk_window_set_keep_above(window, TRUE);
  }
  set_minimum_size(window, panel_width, panel_height);
  gtk_window_resize(window, panel_width, panel_height);

  gboolean has_origin = TRUE;
  if (!opening) {
    gtk_window_get_position(window, &x, &y);
  } else if (self->has_mini_player_origin) {
    x = self->mini_player_x;
    y = self->mini_player_y;
  } else {
    has_origin = FALSE;
  }

  // Keep the whole panel on the screen it opens on.
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window));
  GdkMonitor* monitor =
      has_origin ? gdk_display_get_monitor_at_point(display, x, y)
      : gdk_window != nullptr
          ? gdk_display_get_monitor_at_window(display, gdk_window)
          : gdk_display_get_primary_monitor(display);
  if (monitor == nullptr) monitor = gdk_display_get_monitor(display, 0);
  if (monitor != nullptr) {
    GdkRectangle work;
    gdk_monitor_get_workarea(monitor, &work);
    if (!has_origin) {
      x = work.x + work.width - panel_width - kMiniPlayerScreenInset;
      y = work.y + kMiniPlayerScreenInset;
    }
    x = CLAMP(x, work.x, MAX(work.x, work.x + work.width - panel_width));
    y = CLAMP(y, work.y, MAX(work.y, work.y + work.height - panel_height));
  }
  gtk_window_move(window, x, y);
  return TRUE;
}

// Returns the window to the decorations, size and place it had before.
static void close_mini_player(MyApplication* self) {
  GtkWindow* window = self->window;
  if (!self->mini_player || window == nullptr) return;
  gtk_window_get_position(window, &self->mini_player_x, &self->mini_player_y);
  self->has_mini_player_origin = TRUE;
  self->mini_player = FALSE;
  gtk_window_set_keep_above(window, FALSE);
  gtk_window_set_decorated(window, self->restore_decorated);
  if (self->header_bar != nullptr && self->restore_decorated)
    gtk_widget_show(self->header_bar);
  set_minimum_size(window, kMinimumWidth, kMinimumHeight);
  gtk_window_resize(window, self->restore_width, self->restore_height);
  gtk_window_move(window, self->restore_x, self->restore_y);
  if (self->restore_maximized) gtk_window_maximize(window);
}

static void start_window_drag(MyApplication* self) {
  GtkWindow* window = self->window;
  if (window == nullptr || strcmp(window_mode(self), "fullscreen") == 0) return;
  GdkSeat* seat =
      gdk_display_get_default_seat(gtk_widget_get_display(GTK_WIDGET(window)));
  GdkDevice* pointer = seat != nullptr ? gdk_seat_get_pointer(seat) : nullptr;
  if (pointer == nullptr) return;
  gint root_x = 0;
  gint root_y = 0;
  gdk_device_get_position(pointer, nullptr, &root_x, &root_y);
  gtk_window_begin_move_drag(window, GDK_BUTTON_PRIMARY, root_x, root_y,
                             GDK_CURRENT_TIME);
}

static void toggle_maximized(MyApplication* self) {
  if (gtk_window_is_maximized(self->window)) {
    gtk_window_unmaximize(self->window);
  } else if (strcmp(window_mode(self), "fullscreen") != 0) {
    gtk_window_maximize(self->window);
  }
}

// Does what the desktop is set to do for a double click on a title bar.
static void title_bar_double_click(MyApplication* self) {
  g_autofree gchar* action = nullptr;
  g_object_get(gtk_widget_get_settings(GTK_WIDGET(self->window)),
               "gtk-titlebar-double-click", &action, nullptr);
  if (g_strcmp0(action, "minimize") == 0) {
    gtk_window_iconify(self->window);
  } else if (g_strcmp0(action, "none") != 0) {
    toggle_maximized(self);
  }
}

// Opens the desktop's window menu at the pointer, where it has one.
static void show_system_menu(MyApplication* self) {
  GdkWindow* window = self->window != nullptr
                          ? gtk_widget_get_window(GTK_WIDGET(self->window))
                          : nullptr;
  if (window == nullptr) return;
  GdkSeat* seat = gdk_display_get_default_seat(gdk_window_get_display(window));
  GdkDevice* pointer = seat != nullptr ? gdk_seat_get_pointer(seat) : nullptr;
  if (pointer == nullptr) return;
  // GDK opens the menu for a button event; the page has already had this one.
  g_autoptr(GdkEvent) event = gdk_event_new(GDK_BUTTON_RELEASE);
  event->button.window = GDK_WINDOW(g_object_ref(window));
  event->button.time = GDK_CURRENT_TIME;
  event->button.button = GDK_BUTTON_SECONDARY;
  gdk_window_get_device_position_double(window, pointer, &event->button.x,
                                        &event->button.y, nullptr);
  gdk_device_get_position_double(pointer, nullptr, &event->button.x_root,
                                 &event->button.y_root);
  gdk_event_set_device(event, pointer);
  gdk_window_show_window_menu(window, event);
}

static gdouble number_argument(FlValue* arguments, const gchar* key,
                               gdouble fallback) {
  if (arguments == nullptr ||
      fl_value_get_type(arguments) != FL_VALUE_TYPE_MAP) {
    return fallback;
  }
  FlValue* value = fl_value_lookup_string(arguments, key);
  if (value == nullptr) return fallback;
  switch (fl_value_get_type(value)) {
    case FL_VALUE_TYPE_FLOAT:
      return fl_value_get_float(value);
    case FL_VALUE_TYPE_INT:
      return static_cast<gdouble>(fl_value_get_int(value));
    default:
      return fallback;
  }
}

// Shows the download run on the launcher icon. Ubuntu's dock, KDE Plasma and
// others listen for this signal; elsewhere nobody does.
static void set_download_progress(MyApplication* self, FlValue* arguments) {
  GDBusConnection* bus =
      g_application_get_dbus_connection(G_APPLICATION(self));
  if (bus == nullptr) return;
  FlValue* state = arguments != nullptr &&
                           fl_value_get_type(arguments) == FL_VALUE_TYPE_MAP
                       ? fl_value_lookup_string(arguments, "state")
                       : nullptr;
  const gboolean visible =
      state != nullptr && fl_value_get_type(state) == FL_VALUE_TYPE_STRING &&
      strcmp(fl_value_get_string(state), "none") != 0;
  const gdouble progress =
      visible ? CLAMP(number_argument(arguments, "percent", 0) / 100, 0.0, 1.0)
              : 0.0;
  GVariantBuilder properties;
  g_variant_builder_init(&properties, G_VARIANT_TYPE("a{sv}"));
  g_variant_builder_add(&properties, "{sv}", "progress",
                        g_variant_new_double(progress));
  g_variant_builder_add(&properties, "{sv}", "progress-visible",
                        g_variant_new_boolean(visible));
  g_dbus_connection_emit_signal(
      bus, nullptr, "/com/canonical/unity/launcherentry/mornye",
      "com.canonical.Unity.LauncherEntry", "Update",
      g_variant_new("(sa{sv})", "application://" APPLICATION_ID ".desktop",
                    &properties),
      nullptr);
}

static void export_copy_finished(GObject* source, GAsyncResult* result,
                                 gpointer user_data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(user_data);
  g_autoptr(GError) error = nullptr;
  if (!g_file_copy_finish(G_FILE(source), result, &error)) {
    fl_method_call_respond_error(call, "copy-failed", error->message, nullptr,
                                 nullptr);
    return;
  }
  g_autoptr(FlValue) saved = fl_value_new_bool(TRUE);
  fl_method_call_respond_success(call, saved, nullptr);
}

static void export_dialog_response(GtkNativeDialog* dialog, gint response,
                                   gpointer user_data) {
  g_autoptr(FlMethodCall) call = FL_METHOD_CALL(user_data);
  g_autoptr(GFile) destination =
      gtk_file_chooser_get_file(GTK_FILE_CHOOSER(dialog));
  gtk_native_dialog_destroy(dialog);
  g_object_unref(dialog);
  if (response != GTK_RESPONSE_ACCEPT) {
    g_autoptr(FlValue) cancelled = fl_value_new_bool(FALSE);
    fl_method_call_respond_success(call, cancelled, nullptr);
    return;
  }
  if (destination == nullptr) {
    fl_method_call_respond_error(call, "no-destination",
                                 "The save dialog returned no file.", nullptr,
                                 nullptr);
    return;
  }
  g_autoptr(GFile) source = g_file_new_for_path(
      fl_value_get_string(fl_method_call_get_args(call)));
  if (g_file_equal(source, destination)) {
    g_autoptr(FlValue) saved = fl_value_new_bool(TRUE);
    fl_method_call_respond_success(call, saved, nullptr);
    return;
  }
  g_file_copy_async(source, destination, G_FILE_COPY_OVERWRITE,
                    G_PRIORITY_DEFAULT, nullptr, nullptr, nullptr,
                    export_copy_finished, g_steal_pointer(&call));
}

#if defined(GDK_WINDOWING_X11) && defined(MORNYE_X11_HOTKEYS)
// Passive grabs only for explicitly chosen keys. Lock modifiers must not
// change the shortcut, so register all Caps Lock / Num Lock combinations.
static const unsigned int kLocks[] = {0, LockMask, Mod2Mask, LockMask | Mod2Mask};

static GdkFilterReturn hot_key_filter(GdkXEvent* raw, GdkEvent*, gpointer data) {
  auto* self = MY_APPLICATION(data);
  auto* event = static_cast<XEvent*>(raw);
  if (event->type != KeyPress) return GDK_FILTER_CONTINUE;
  const auto& key = event->xkey;
  const guint mask = key.state & (ShiftMask | ControlMask | Mod1Mask | Mod4Mask);
  const guint packed = (mask << 8) | key.keycode;
  auto id = g_hash_table_lookup(self->hot_keys, GUINT_TO_POINTER(packed));
  if (!id) return GDK_FILTER_CONTINUE;
  g_autoptr(FlValue) value = fl_value_new_int(GPOINTER_TO_INT(id) - 1);
  fl_method_channel_invoke_method(self->window_channel, "hotKey", value,
                                nullptr, nullptr, nullptr);
  return GDK_FILTER_REMOVE;
}

static void release_hot_key(gpointer packed) {
  auto* display = GDK_DISPLAY_XDISPLAY(gdk_display_get_default());
  const guint key = GPOINTER_TO_UINT(packed);
  for (auto lock : kLocks) {
    XUngrabKey(display, key & 255, (key >> 8) | lock, DefaultRootWindow(display));
  }
  XFlush(display);
}

static bool set_hot_key(MyApplication* self, int id, int code, int modifiers) {
  auto* gdk = gdk_display_get_default();
  if (!GDK_IS_X11_DISPLAY(gdk) || id < 0 || code > 255) return false;
  if (!self->hot_keys) {
    self->hot_keys = g_hash_table_new_full(g_direct_hash, g_direct_equal,
                                          release_hot_key, nullptr);
    gdk_window_add_filter(nullptr, hot_key_filter, self);
  }
  GHashTableIter iter;
  gpointer value;
  g_hash_table_iter_init(&iter, self->hot_keys);
  while (g_hash_table_iter_next(&iter, nullptr, &value)) {
    if (GPOINTER_TO_INT(value) == id + 1) g_hash_table_iter_remove(&iter);
  }
  if (code < 0) return true;
  if (code < 8) return false;
  auto* display = GDK_DISPLAY_XDISPLAY(gdk);
  const guint mask = ((modifiers & 1) ? Mod1Mask : 0) |
                     ((modifiers & 2) ? ControlMask : 0) |
                     ((modifiers & 4) ? ShiftMask : 0) |
                     ((modifiers & 8) ? Mod4Mask : 0);
  auto packed = GUINT_TO_POINTER((mask << 8) | code);
  if (g_hash_table_contains(self->hot_keys, packed)) return false;
  gdk_x11_display_error_trap_push(gdk);
  for (auto lock : kLocks) {
    XGrabKey(display, code, mask | lock, DefaultRootWindow(display), False,
             GrabModeAsync, GrabModeAsync);
  }
  if (gdk_x11_display_error_trap_pop(gdk) != 0) {
    release_hot_key(packed);
    return false;
  }
  g_hash_table_insert(self->hot_keys, packed, GINT_TO_POINTER(id + 1));
  return true;
}
#endif

static void window_method_call_cb(FlMethodChannel* channel,
                                  FlMethodCall* method_call,
                                  gpointer user_data) {
  MyApplication* self = MY_APPLICATION(user_data);
  const gchar* method = fl_method_call_get_name(method_call);
  FlValue* arguments = fl_method_call_get_args(method_call);
  g_autoptr(FlMethodResponse) response = nullptr;
  if (strcmp(method, "setTrayMenu") == 0) {
    set_tray_menu(self, arguments);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "setDownloadProgress") == 0) {
    set_download_progress(self, arguments);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "setHotKey") == 0) {
    bool registered = false;
#if defined(GDK_WINDOWING_X11) && defined(MORNYE_X11_HOTKEYS)
    registered = set_hot_key(self, number_argument(arguments, "id", -1),
                             number_argument(arguments, "code", -1),
                             number_argument(arguments, "modifiers", 0));
#endif
    g_autoptr(FlValue) value = fl_value_new_bool(registered);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(value));
  } else if (strcmp(method, "saveExportFile") == 0 && arguments != nullptr &&
      fl_value_get_type(arguments) == FL_VALUE_TYPE_STRING) {
    GtkFileChooserNative* dialog = gtk_file_chooser_native_new(
        nullptr, self->window, GTK_FILE_CHOOSER_ACTION_SAVE, nullptr, nullptr);
    g_autofree gchar* name =
        g_path_get_basename(fl_value_get_string(arguments));
    gtk_file_chooser_set_current_name(GTK_FILE_CHOOSER(dialog), name);
    gtk_file_chooser_set_do_overwrite_confirmation(GTK_FILE_CHOOSER(dialog),
                                                  TRUE);
    gtk_native_dialog_set_modal(GTK_NATIVE_DIALOG(dialog), TRUE);
    g_signal_connect(dialog, "response", G_CALLBACK(export_dialog_response),
                     g_object_ref(method_call));
    gtk_native_dialog_show(GTK_NATIVE_DIALOG(dialog));
    return;
  } else if (strcmp(method, "openMiniPlayer") == 0) {
    g_autoptr(FlValue) opened = fl_value_new_bool(open_mini_player(
        self, number_argument(arguments, "width", 360),
        number_argument(arguments, "height", 140)));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(opened));
  } else if (strcmp(method, "closeMiniPlayer") == 0) {
    close_mini_player(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "startDrag") == 0) {
    start_window_drag(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "getWindowFrame") == 0) {
    g_autoptr(FlValue) frame = window_frame(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(frame));
  } else if (strcmp(method, "showSystemMenu") == 0) {
    show_system_menu(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "getWindowMode") == 0) {
    g_autoptr(FlValue) value = fl_value_new_string(window_mode(self));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(value));
  } else if (strcmp(method, "conservePower") == 0) {
    bool conserve = false;
#if GLIB_CHECK_VERSION(2, 70, 0)
    g_autoptr(GPowerProfileMonitor) monitor = g_power_profile_monitor_dup_default();
    conserve = monitor && g_power_profile_monitor_get_power_saver_enabled(monitor);
#endif
    g_autoptr(FlValue) value = fl_value_new_bool(conserve);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(value));
  } else if (strcmp(method, "isFullScreen") == 0) {
    g_autoptr(FlValue) value =
        fl_value_new_bool(strcmp(window_mode(self), "fullscreen") == 0);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(value));
  } else if (strcmp(method, "setWindowMode") == 0) {
    FlValue* mode = arguments != nullptr &&
                            fl_value_get_type(arguments) == FL_VALUE_TYPE_MAP
                        ? fl_value_lookup_string(arguments, "mode")
                        : nullptr;
    g_autoptr(FlValue) accepted = fl_value_new_bool(set_window_mode(
        self, mode != nullptr && fl_value_get_type(mode) == FL_VALUE_TYPE_STRING
                  ? fl_value_get_string(mode)
                  : nullptr));
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(accepted));
  } else if (strcmp(method, "showWindow") == 0) {
    restore_tray_window(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "minimizeWindow") == 0) {
    gtk_window_iconify(self->window);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "zoomWindow") == 0) {
    toggle_maximized(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "titleBarDoubleClick") == 0) {
    title_bar_double_click(self);
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else if (strcmp(method, "closeWindow") == 0) {
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
    fl_method_call_respond(method_call, response, nullptr);
    gtk_window_close(self->window);
    return;
  } else if (strcmp(method, "startResize") == 0) {
    if (self->borderless && !self->mini_player) {
      FlValue* edge = arguments != nullptr &&
                              fl_value_get_type(arguments) == FL_VALUE_TYPE_MAP
                          ? fl_value_lookup_string(arguments, "edge")
                          : nullptr;
      const gboolean left =
          edge != nullptr && fl_value_get_type(edge) == FL_VALUE_TYPE_STRING &&
          strcmp(fl_value_get_string(edge), "bottomLeft") == 0;
      GdkSeat* seat = gdk_display_get_default_seat(
          gtk_widget_get_display(GTK_WIDGET(self->window)));
      GdkDevice* pointer =
          seat != nullptr ? gdk_seat_get_pointer(seat) : nullptr;
      if (pointer != nullptr) {
        gint x = 0;
        gint y = 0;
        gdk_device_get_position(pointer, nullptr, &x, &y);
        gtk_window_begin_resize_drag(
            self->window,
            left ? GDK_WINDOW_EDGE_SOUTH_WEST : GDK_WINDOW_EDGE_SOUTH_EAST,
            GDK_BUTTON_PRIMARY, x, y, GDK_CURRENT_TIME);
      }
    }
    response = FL_METHOD_RESPONSE(fl_method_success_response_new(nullptr));
  } else {
    response = FL_METHOD_RESPONSE(fl_method_not_implemented_response_new());
  }
  fl_method_call_respond(method_call, response, nullptr);
}

static gboolean register_url_scheme_idle_cb(gpointer /*user_data*/) {
  register_url_scheme();
  return G_SOURCE_REMOVE;
}

static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

#ifdef GDK_WINDOWING_WAYLAND
static void remember_renderer_scale(GtkWidget* renderer, gpointer) {
  g_object_set_data(G_OBJECT(renderer), "mornye-renderer-scale",
                    GINT_TO_POINTER(gtk_widget_get_scale_factor(renderer)));
}

// Flutter 3.50.1 sets wl_surface buffer scale only at realization. Recreate
// the renderer's surface after GTK moves it to another scale. Remove when
// the pinned engine includes flutter/flutter#197763.
static gboolean refresh_wayland_scale(gpointer data) {
  GtkWidget* renderer = GTK_WIDGET(data);
  g_object_set_data(G_OBJECT(renderer), "mornye-scale-pending", nullptr);
  GtkWidget* view = gtk_widget_get_ancestor(renderer, fl_view_get_type());
  const gint surface_scale = GPOINTER_TO_INT(
      g_object_get_data(G_OBJECT(renderer), "mornye-renderer-scale"));
  if (view == nullptr || !gtk_widget_get_mapped(renderer) ||
      surface_scale == gtk_widget_get_scale_factor(renderer))
    return G_SOURCE_REMOVE;

  // The view's realize handler starts its engine. Only the renderer's GTK
  // class handler should run again, to rebuild EGL at the new scale.
  const guint realize = g_signal_lookup("realize", GTK_TYPE_WIDGET);
  const auto match =
      static_cast<GSignalMatchType>(G_SIGNAL_MATCH_ID | G_SIGNAL_MATCH_DATA);
  if (g_signal_handlers_block_matched(renderer, match, realize, 0, nullptr,
                                      nullptr, view) != 0) {
    const EGLDisplay display = eglGetCurrentDisplay();
    const EGLContext context = eglGetCurrentContext();
    const EGLSurface draw = eglGetCurrentSurface(EGL_DRAW);
    const EGLSurface read = eglGetCurrentSurface(EGL_READ);
    gtk_widget_unrealize(renderer);
    gtk_widget_map(renderer);
    // The renderer's realize handler binds its render context to this GTK
    // thread. Give it back to the raster thread before the next frame.
    if (context != EGL_NO_CONTEXT) {
      eglMakeCurrent(display, draw, read, context);
    } else if (eglGetCurrentContext() != EGL_NO_CONTEXT) {
      eglMakeCurrent(eglGetCurrentDisplay(), EGL_NO_SURFACE, EGL_NO_SURFACE,
                     EGL_NO_CONTEXT);
    }
    g_signal_handlers_unblock_matched(renderer, match, realize, 0, nullptr,
                                      nullptr, view);
  }
  return G_SOURCE_REMOVE;
}

static void wayland_scale_changed(GtkWidget* renderer, GParamSpec*, gpointer) {
  if (g_object_get_data(G_OBJECT(renderer), "mornye-scale-pending")) return;
  g_object_set_data(G_OBJECT(renderer), "mornye-scale-pending",
                    GINT_TO_POINTER(1));
  g_idle_add_full(G_PRIORITY_DEFAULT_IDLE, refresh_wayland_scale,
                  g_object_ref(renderer), g_object_unref);
}

static void watch_wayland_renderer(GtkWidget* child, gpointer) {
  if (g_strcmp0(G_OBJECT_TYPE_NAME(child), "FlViewRendererSubsurface") == 0) {
    g_signal_connect_after(child, "realize", G_CALLBACK(remember_renderer_scale),
                           nullptr);
    g_signal_connect(child, "notify::scale-factor",
                     G_CALLBACK(wayland_scale_changed), nullptr);
  } else if (GTK_IS_CONTAINER(child)) {
    gtk_container_forall(GTK_CONTAINER(child), watch_wayland_renderer, nullptr);
  }
}
#endif

static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  // Single instance: a second launch activates the running window.
  GList* windows = gtk_application_get_windows(GTK_APPLICATION(application));
  if (windows != nullptr) {
    self->tray_hidden = FALSE;
    gtk_window_present(GTK_WINDOW(windows->data));
    return;
  }

  g_idle_add(register_url_scheme_idle_cb, nullptr);

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  self->window = window;
  // FlView installs a delete-event handler at realization which asks the
  // engine to exit and stops propagation. Decide whether to hide first.
  g_signal_connect(window, "delete-event", G_CALLBACK(tray_close_cb), self);

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);
  // Creating the view initializes EGL. The engine reads the Impeller
  // setting when GTK realizes the view, so select it before showing it.
  FlView* view = fl_view_new(project);
  self->software_rendering =
      uses_software_rendering(gtk_widget_get_display(GTK_WIDGET(view)));
  const auto graphics = display_settings(self->software_rendering);
  fl_dart_project_set_enable_impeller(project, graphics.impeller);

  // Without an own title bar, use a header bar when running in GNOME as this
  // is the common style used by applications and is the setup most users will
  // be using (e.g. Ubuntu desktop).
  // If running on X and not using GNOME then just use a traditional title bar
  // in case the window manager does more exotic layout, e.g. tiling.
  // If running on Wayland assume the header bar will work (may need changing
  // if future cases occur).
  self->own_title_bar =
      !graphics.system_title_bar && supports_own_title_bar(window);
  gboolean use_header_bar = !self->own_title_bar;
#ifdef GDK_WINDOWING_X11
  GdkScreen* screen = gtk_window_get_screen(window);
  if (GDK_IS_X11_SCREEN(screen)) {
    const gchar* wm_name = gdk_x11_screen_get_window_manager_name(screen);
    if (g_strcmp0(wm_name, "GNOME Shell") != 0) {
      use_header_bar = FALSE;
    }
  }
#endif
  if (use_header_bar) {
    GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
    gtk_widget_show(GTK_WIDGET(header_bar));
    gtk_header_bar_set_title(header_bar, "Mornye");
    gtk_header_bar_set_show_close_button(header_bar, TRUE);
    gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));
    self->header_bar = GTK_WIDGET(header_bar);
  } else {
    if (self->own_title_bar) hide_title_bar(window);
    gtk_window_set_title(window, "Mornye");
  }

  gtk_window_set_default_size(window, 1280, 800);
  set_minimum_size(window, kMinimumWidth, kMinimumHeight);
  restore_window_state(self);
  g_signal_connect(window, "size-allocate", G_CALLBACK(size_allocate_cb), self);

  g_autofree gchar* executable = g_file_read_link("/proc/self/exe", nullptr);
  if (executable != nullptr) {
    g_autofree gchar* bundle_dir = g_path_get_dirname(executable);
    g_autofree gchar* icon_path =
        g_build_filename(bundle_dir, "data", "mornye.png", nullptr);
    gtk_window_set_icon_from_file(window, icon_path, nullptr);
    self->tray_icon = g_steal_pointer(&icon_path);
  }

  GdkRGBA background_color;
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // A Wayland compositor must configure the parent before Flutter can
  // present the first subsurface frame. Waiting for that frame to show the
  // parent leaves tiling compositors waiting on a hidden window.
#ifdef GDK_WINDOWING_WAYLAND
  if (GDK_IS_WAYLAND_DISPLAY(gtk_widget_get_display(GTK_WIDGET(window)))) {
    gtk_container_forall(GTK_CONTAINER(view), watch_wayland_renderer, nullptr);
    gtk_widget_show(GTK_WIDGET(window));
  } else
#endif
  {
    g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                             self);
  }
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));

  g_signal_connect(window, "window-state-event", G_CALLBACK(window_state_cb),
                   self);
  g_signal_connect_object(gtk_widget_get_settings(GTK_WIDGET(window)),
                          "notify::gtk-decoration-layout",
                          G_CALLBACK(notify_window_frame), self,
                          G_CONNECT_SWAPPED);
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->window_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "com.zarz.mornye/window", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->window_channel, window_method_call_cb, self, nullptr);
  self->audio_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "com.zarz.mornye/open_audio", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->audio_channel, audio_method_call_cb, self, nullptr);
  self->app_action_channel = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "com.zarz.mornye/app_actions", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(
      self->app_action_channel, app_action_method_call_cb, self, nullptr);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  // The primary instance creates its window (and registers the plugins)
  // before GLib emits "command-line", so app_links sees the launch URL.
  if (!g_application_get_is_remote(application)) {
    g_application_activate(application);
  }
  *exit_status = 0;

  // Not handled here: GLib sends the command line to the primary instance,
  // which emits "command-line" there. app_links reads a forwarded
  // mornye:// URL from it; the handler below raises the window.
  return FALSE;
}

static gint my_application_command_line(GApplication* application,
                                        GApplicationCommandLine* command_line) {
  MyApplication* self = MY_APPLICATION(application);
  gint count = 0;
  g_auto(GStrv) args =
      g_application_command_line_get_arguments(command_line, &count);
  const gchar* action = app_action_argument(args, count);
  if (action != nullptr && self->window != nullptr) {
    run_app_action(self, action);
    return 0;
  }
  g_application_activate(application);
  g_autoptr(FlValue) files = fl_value_new_list();
  for (gint i = 1; i < count; ++i) {
    if (args[i][0] == '-') continue;
    g_autofree gchar* scheme = g_uri_parse_scheme(args[i]);
    if (scheme != nullptr && strcmp(scheme, "file") != 0) continue;
    g_autoptr(GFile) file =
        g_application_command_line_create_file_for_arg(command_line, args[i]);
    g_autofree gchar* path = g_file_get_path(file);
    if (path != nullptr) fl_value_append_take(files, fl_value_new_string(path));
  }
  if (fl_value_get_length(files) != 0) {
    if (self->audio_ready) {
      fl_method_channel_invoke_method(self->audio_channel, "open", files,
                                      nullptr, nullptr, nullptr);
    } else if (fl_value_get_length(self->pending_audio) < 32) {
      fl_value_append(self->pending_audio, files);
    }
  }
  return 0;
}

static void my_application_startup(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

static void my_application_shutdown(GApplication* application) {
  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
#if defined(GDK_WINDOWING_X11) && defined(MORNYE_X11_HOTKEYS)
  if (self->hot_keys) {
    gdk_window_remove_filter(nullptr, hot_key_filter, self);
    g_clear_pointer(&self->hot_keys, g_hash_table_unref);
  }
#endif
  if (self->indicator) {
    g_signal_handlers_disconnect_by_data(self->indicator, self);
    g_clear_object(&self->indicator);
  }
  g_clear_pointer(&self->tray_icon, g_free);
  g_clear_object(&self->window_channel);
  g_clear_object(&self->audio_channel);
  g_clear_object(&self->app_action_channel);
  g_clear_pointer(&self->pending_app_action, g_free);
  g_clear_pointer(&self->pending_audio, fl_value_unref);
  self->window = nullptr;
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->command_line = my_application_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {
  self->pending_audio = fl_value_new_list();
}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  // Unique on the session bus: later launches (for example a mornye://
  // callback from the browser, `Exec=mornye %u`) forward their whole command
  // line to this process. URLs arrive as arguments, so "open" is not used.
  return MY_APPLICATION(g_object_new(
      my_application_get_type(), "application-id", APPLICATION_ID, "flags",
      G_APPLICATION_HANDLES_COMMAND_LINE, nullptr));
}
