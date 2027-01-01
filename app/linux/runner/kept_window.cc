#include "kept_window.h"

#include <algorithm>

// All of it is in one small file, which has nothing about money in it.
static const char kWindow[] = "Window";
static const char kLayout[] = "Layout";

static gchar* path_of_file() {
  return g_build_filename(g_get_user_config_dir(), APPLICATION_ID, "window.ini",
                          nullptr);
}

// Empty if there is none, or if it can't be read: that is no reason to keep
// somebody from their ledger.
static GKeyFile* read_file() {
  GKeyFile* file = g_key_file_new();
  g_autofree gchar* path = path_of_file();
  g_key_file_load_from_file(file, path, G_KEY_FILE_NONE, nullptr);
  return file;
}

static gboolean write_file(GKeyFile* file, GError** error) {
  g_autofree gchar* path = path_of_file();
  g_autofree gchar* folder = g_path_get_dirname(path);
  g_mkdir_with_parents(folder, 0700);
  return g_key_file_save_to_file(file, path, error);
}

static gboolean on_close(GtkWidget* widget, GdkEvent* event, gpointer) {
  GtkWindow* window = GTK_WINDOW(widget);
  g_autoptr(GKeyFile) file = read_file();
  gboolean is_maximized = gtk_window_is_maximized(window);
  g_key_file_set_boolean(file, kWindow, "maximized", is_maximized);
  // Otherwise the size from before is what it goes back to.
  if (!is_maximized) {
    int width, height;
    gtk_window_get_size(window, &width, &height);
    g_key_file_set_integer(file, kWindow, "width", width);
    g_key_file_set_integer(file, kWindow, "height", height);
  }
  write_file(file, nullptr);
  // The window closes as usual.
  return FALSE;
}

void keep_window(GtkWindow* window) {
  g_autoptr(GKeyFile) file = read_file();
  int width = g_key_file_get_integer(file, kWindow, "width", nullptr);
  int height = g_key_file_get_integer(file, kWindow, "height", nullptr);
  if (width <= 0 || height <= 0) {
    width = kFirstWidth;
    height = kFirstHeight;
  }
  // The screen can be smaller than the one of the last time.
  GdkDisplay* display = gtk_widget_get_display(GTK_WIDGET(window));
  GdkMonitor* monitor = gdk_display_get_primary_monitor(display);
  if (monitor == nullptr) monitor = gdk_display_get_monitor(display, 0);
  if (monitor != nullptr) {
    GdkRectangle area;
    gdk_monitor_get_workarea(monitor, &area);
    width = std::min(width, area.width);
    height = std::min(height, area.height);
  }
  gtk_window_set_default_size(window, width, height);
  if (g_key_file_get_boolean(file, kWindow, "maximized", nullptr)) {
    gtk_window_maximize(window);
  }
  g_signal_connect(window, "delete-event", G_CALLBACK(on_close), nullptr);
}

FlValue* read_layout() {
  g_autoptr(GKeyFile) file = read_file();
  g_auto(GStrv) keys = g_key_file_get_keys(file, kLayout, nullptr, nullptr);
  if (keys == nullptr) return nullptr;
  FlValue* layout = fl_value_new_map();
  for (gchar** key = keys; *key != nullptr; key++) {
    g_autofree gchar* value = g_key_file_get_value(file, kLayout, *key, nullptr);
    if (value == nullptr) continue;
    gchar* end = nullptr;
    double number = g_ascii_strtod(value, &end);
    if (g_str_equal(value, "true") || g_str_equal(value, "false")) {
      fl_value_set_string_take(
          layout, *key, fl_value_new_bool(g_str_equal(value, "true")));
    } else if (end != value && *end == '\0') {
      fl_value_set_string_take(layout, *key, fl_value_new_float(number));
    }
  }
  return layout;
}

gboolean write_layout(FlValue* layout, GError** error) {
  g_autoptr(GKeyFile) file = read_file();
  g_key_file_remove_group(file, kLayout, nullptr);
  for (size_t i = 0; i < fl_value_get_length(layout); i++) {
    const gchar* key = fl_value_get_string(fl_value_get_map_key(layout, i));
    FlValue* value = fl_value_get_map_value(layout, i);
    switch (fl_value_get_type(value)) {
      case FL_VALUE_TYPE_BOOL:
        g_key_file_set_boolean(file, kLayout, key, fl_value_get_bool(value));
        break;
      case FL_VALUE_TYPE_INT:
        g_key_file_set_int64(file, kLayout, key, fl_value_get_int(value));
        break;
      case FL_VALUE_TYPE_FLOAT:
        g_key_file_set_double(file, kLayout, key, fl_value_get_float(value));
        break;
      default:
        break;
    }
  }
  return write_file(file, error);
}
