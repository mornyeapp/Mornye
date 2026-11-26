#include "url_scheme.h"

#include <gio/gio.h>
#include <glib/gstdio.h>
#include <stdlib.h>
#include <string.h>

static const char kSchemeType[] = "x-scheme-handler/mornye";
static const char kHandlerName[] = "Mornye";
// GIO names the entry it writes userapp-<name>-XXXXXX.desktop.
static const char kEntryPrefix[] = "userapp-Mornye-";
static const char kEntrySuffix[] = ".desktop";
static const size_t kEntryRandomLength = 6;

// Whether an Exec line starts the program at `self_real`.
static gboolean starts_program(const gchar* commandline,
                               const gchar* self_real) {
  if (commandline == nullptr || self_real == nullptr) return FALSE;
  // The path is quoted, which g_app_info_get_executable() does not undo.
  gint argc = 0;
  g_auto(GStrv) argv = nullptr;
  if (!g_shell_parse_argv(commandline, &argc, &argv, nullptr) || argc < 1) {
    return FALSE;
  }
  g_autofree gchar* found = g_find_program_in_path(argv[0]);
  g_autofree gchar* found_real =
      found != nullptr ? realpath(found, nullptr) : nullptr;
  return g_strcmp0(found_real, self_real) == 0;
}

// Whether `name` in `directory` is an entry this function's caller had GIO
// write: its file name, name, hidden flag and URL argument all match.
static gboolean is_written_entry(const gchar* directory, const gchar* name) {
  if (!g_str_has_prefix(name, kEntryPrefix) ||
      !g_str_has_suffix(name, kEntrySuffix) ||
      strlen(name) !=
          strlen(kEntryPrefix) + kEntryRandomLength + strlen(kEntrySuffix)) {
    return FALSE;
  }
  g_autofree gchar* path = g_build_filename(directory, name, nullptr);
  g_autoptr(GKeyFile) entry = g_key_file_new();
  if (!g_key_file_load_from_file(entry, path, G_KEY_FILE_NONE, nullptr)) {
    return FALSE;
  }
  g_autofree gchar* entry_name =
      g_key_file_get_string(entry, G_KEY_FILE_DESKTOP_GROUP,
                            G_KEY_FILE_DESKTOP_KEY_NAME, nullptr);
  g_autofree gchar* exec =
      g_key_file_get_string(entry, G_KEY_FILE_DESKTOP_GROUP,
                            G_KEY_FILE_DESKTOP_KEY_EXEC, nullptr);
  return g_strcmp0(entry_name, kHandlerName) == 0 && exec != nullptr &&
         g_str_has_suffix(exec, " %u") &&
         g_key_file_get_boolean(entry, G_KEY_FILE_DESKTOP_GROUP,
                                G_KEY_FILE_DESKTOP_KEY_NO_DISPLAY, nullptr);
}

// Removes the written entries in `directory` except `keep`; returns how many.
static int remove_written_entries(const gchar* directory, const gchar* keep) {
  g_autoptr(GDir) entries = g_dir_open(directory, 0, nullptr);
  if (entries == nullptr) return 0;
  int removed = 0;
  const gchar* name = nullptr;
  while ((name = g_dir_read_name(entries)) != nullptr) {
    if (g_strcmp0(name, keep) == 0 || !is_written_entry(directory, name)) {
      continue;
    }
    g_autofree gchar* path = g_build_filename(directory, name, nullptr);
    if (g_remove(path) == 0) removed++;
  }
  return removed;
}

void register_url_scheme() {
  // An AppImage runs from a new mount on every launch; its file stays put.
  const gchar* appimage = g_getenv("APPIMAGE");
  g_autofree gchar* self_path =
      appimage != nullptr ? g_strdup(appimage)
                          : g_file_read_link("/proc/self/exe", nullptr);
  if (self_path == nullptr) return;
  g_autofree gchar* self_real = realpath(self_path, nullptr);

  g_autoptr(GAppInfo) handler = g_app_info_get_default_for_uri_scheme("mornye");
  const gboolean registered =
      handler != nullptr &&
      starts_program(g_app_info_get_commandline(handler), self_real);
  if (!registered) g_clear_object(&handler);

  // Versions up to 5.4.5 wrote a new entry on every launch.
  g_autofree gchar* directory =
      g_build_filename(g_get_user_data_dir(), "applications", nullptr);
  const int removed = remove_written_entries(
      directory, registered ? g_app_info_get_id(handler) : nullptr);
  if (registered && removed == 0) return;

  g_autoptr(GError) error = nullptr;
  if (handler == nullptr) {
    // GIO appends " %u" and writes a hidden entry plus the mimeapps default.
    g_autofree gchar* commandline = g_shell_quote(self_path);
    handler = g_app_info_create_from_commandline(
        commandline, kHandlerName, G_APP_INFO_CREATE_SUPPORTS_URIS, &error);
  }
  // mimeapps.list still names every removed entry.
  if (removed > 0) g_app_info_reset_type_associations(kSchemeType);
  if (handler == nullptr ||
      !g_app_info_set_as_default_for_type(handler, kSchemeType, &error)) {
    g_warning("Could not register the mornye:// handler: %s",
              error != nullptr ? error->message : "unknown error");
  }
}
